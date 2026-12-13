import Foundation
import Network

// One snapshot serves every league and team. Server numbers only live in a short detail cache.
actor MatchService {
  private struct Entry {
    let bytes: Data
    let etag: String?
    var checked: Double
  }
  private var cache = [URL: Entry]()
  private var retryAfter = 0.0
  private var requests = [Double]()
  private var pending = [URL: Task<[WebMatch], Error>]()

  func load(_ match: WebMatch? = nil) async throws -> [WebMatch] {
    guard match.map({ EmbedSE.validID($0.id) }) ?? true else { throw SourceError.invalid }
    let url = match.map { EmbedSE.root.appendingPathComponent($0.id) } ?? EmbedSE.root
    if let work = pending[url] { return try await work.value }
    if let cached = cache[url], utc - cached.checked < 30 {
      return try EmbedSE.parse(cached.bytes, now: utc, detail: match)
    }
    requests.removeAll { utc - $0 > 60 }
    guard utc >= retryAfter, requests.count < 24 else { throw SourceError.capacity }
    requests.append(utc)
    let task = Task { try await download(url, match: match) }
    pending[url] = task
    defer { pending[url] = nil }
    return try await task.value
  }

  private func download(_ url: URL, match: WebMatch?) async throws -> [WebMatch] {
    cache = cache.filter { utc - $0.value.checked < 300 }
    var request = URLRequest(
      url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue(cache[url]?.etag, forHTTPHeaderField: "If-None-Match")
    let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let (body, response) = try await session.bytes(for: request)
    guard let http = response as? HTTPURLResponse else { throw SourceError.invalid }
    if http.statusCode == 429 {
      retryAfter = utc + EmbedSE.retryDelay(http.value(forHTTPHeaderField: "Retry-After"), now: utc)
      throw SourceError.capacity
    }
    if http.statusCode == 304, var entry = cache[url] {
      entry.checked = utc
      cache[url] = entry
      return try EmbedSE.parse(entry.bytes, now: utc, detail: match)
    }
    guard http.statusCode == 200, http.expectedContentLength <= 3_000_000 else {
      throw SourceError.unavailable
    }
    var data = Data()
    for try await byte in body {
      guard data.count < 3_000_000 else { throw SourceError.large }
      data.append(byte)
    }
    let parsed = try EmbedSE.parse(data, now: utc, detail: match)
    cache[url] = Entry(bytes: data, etag: http.value(forHTTPHeaderField: "ETag"), checked: utc)
    return parsed
  }
}

extension Deck {
  // Check a small, diverse set once per refresh window. Never probe private subscriptions.
  func checkPublic(_ rows: [Channel], generation: UUID) async {
    var accounts = Set<String>()
    for channel in rows where channel.kind == "public" {
      guard refreshID == generation, active, online, autoFind, !testing, !pressure,
        !waitingForNetwork, !usingWebPlayer, tiles.isEmpty, !Task.isCancelled,
        !network.currentPath.isExpensive, !network.currentPath.isConstrained,
        accounts.count < 10, checkedChannels.count < 5
      else { return }
      guard let url = mediaURL(channel.url), url.scheme == "https",
        url.pathExtension.lowercased() == "m3u8", accounts.insert(channel.account).inserted
      else { continue }
      let slot = UUID().uuidString
      guard
        capacity.reserve(
          slot, account: channel.account, limit: channel.limit, now: clockNow, probe: true)
      else { continue }
      defer { capacity.release(slot) }
      do {
        var text = String(decoding: try await fetch(url, limit: 262144, timeout: 4), as: UTF8.self)
        if let next = NativeCheck.variant(text, at: url) {
          guard active, online, !pressure, tiles.isEmpty, !Task.isCancelled else { return }
          text = String(decoding: try await fetch(next, limit: 262144, timeout: 4), as: UTF8.self)
        }
        if NativeCheck.media(text), refreshID == generation, !Task.isCancelled, autoFind {
          checkedChannels.append(channel)
        }
      } catch { continue }
    }
  }
}
