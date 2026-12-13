import CryptoKit
import Foundation
import Security
import SwiftUI

var utc: Double { Date().timeIntervalSince1970 }
var clockNow: Double { ProcessInfo.processInfo.systemUptime }

enum Vault {
  static func item(_ name: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "tv.sportsdeck.viewer", kSecAttrAccount as String: name,
    ]
  }
  static func get(_ name: String) -> Data? {
    var q = item(name)
    q[kSecReturnData as String] = true
    var data: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &data) == errSecSuccess else { return nil }
    return data as? Data
  }
  static func put(_ name: String, _ bytes: Data) throws {
    let q = item(name)
    let value = [kSecValueData as String: bytes]
    var status = SecItemUpdate(q as CFDictionary, value as CFDictionary)
    if status == errSecItemNotFound {
      var entry = q.merging(value) { _, v in v }
      entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      status = SecItemAdd(entry as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw SourceError.unauthorized }
  }
  static func cipher() throws -> SymmetricKey {
    if let data = get("cache") { return SymmetricKey(data: data) }
    let k = SymmetricKey(size: .bits256)
    try put("cache", k.withUnsafeBytes { Data($0) })
    return k
  }
  static var file: URL {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(
      "deck.v1")
  }
  static func cache(_ value: Catalog) throws {
    let data = try JSONEncoder().encode(value)
    try AES.GCM.seal(data, using: cipher()).combined?.write(to: file, options: .atomic)
  }
  static func read() throws -> Catalog {
    let data = try AES.GCM.open(.init(combined: Data(contentsOf: file)), using: cipher())
    return try JSONDecoder().decode(Catalog.self, from: data)
  }
}
struct Source: Identifiable, Codable {
  var id = UUID().uuidString, name = "", kind = "M3U", url = "", guide = "", user = "",
    password = "", limit = 1, enabled = true
  func load() async throws -> Catalog {
    guard let base = mediaURL(url) else { throw SourceError.invalid }
    var channels: [Channel] = []
    var epg = mediaURL(guide)
    switch kind {
    case "Stream":
      channels = [
        Channel(
          id: key(id), account: id, name: name, guide: name, group: "Direct", url: url, limit: limit
        )
      ]
    case "Xtream":
      guard !user.isEmpty, !password.isEmpty else { throw SourceError.invalid }
      func api(_ route: String, action: String? = nil) throws -> URL {
        var parts = URLComponents(
          url: base.appendingPathComponent(route), resolvingAgainstBaseURL: false)
        var items = [
          URLQueryItem(name: "username", value: user),
          URLQueryItem(name: "password", value: password),
        ]
        if let action { items.append(.init(name: "action", value: action)) }
        parts?.queryItems = items
        guard let result = parts?.url else { throw SourceError.invalid }
        return result
      }
      let data = try await fetch(api("player_api.php", action: "get_live_streams"))
      guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
        throw SourceError.invalid
      }
      for row in rows.prefix(20000) {
        guard let number = row["stream_id"], let label = row["name"] as? String else { continue }
        let stream = base.appendingPathComponent("live").appendingPathComponent(user)
          .appendingPathComponent(password).appendingPathComponent("\(number).m3u8")
        channels.append(
          Channel(
            id: key(id + String(describing: number)), account: id, name: label,
            guide: row["epg_channel_id"] as? String ?? "", group: "Xtream",
            url: stream.absoluteString, limit: limit))
      }
      if epg == nil { epg = try api("xmltv.php") }
    default:
      let data = try await fetch(base)
      let text = String(decoding: try expand(data), as: UTF8.self)
      channels = try Playlist.parse(text, account: id, base: base, limit: limit)
      if epg == nil { epg = Playlist.declaredGuide(text, base: base) }
    }
    guard !channels.isEmpty else { throw SourceError.invalid }
    var events = [Event]()
    if let epg {
      // An optional guide outage shouldn't remove every working playback URL.
      events = (try? XMLGuide(channels, now: utc).read(await fetch(epg))) ?? []
    }
    return Catalog(channels: channels, events: events)
  }
}
final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}
func fetch(
  _ url: URL, token: String = "", body: [String: String]? = nil, limit: Int = 24_000_000,
  timeout: Double = 20
)
  async throws -> Data
{
  var req = URLRequest(
    url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
  if !token.isEmpty { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
  if let body {
    req.httpMethod = "POST"
    req.httpBody = try JSONEncoder().encode(body)
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
  }
  let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  let (stream, resp) = try await session.bytes(for: req)
  guard let code = (resp as? HTTPURLResponse)?.statusCode else { throw SourceError.invalid }
  if code == 429 || code == 409 { throw SourceError.capacity }
  if [401, 403].contains(code) { throw SourceError.unauthorized }
  guard (200...299).contains(code), resp.expectedContentLength <= limit else {
    throw SourceError.unavailable
  }
  var data = Data()
  for try await byte in stream {
    if data.count >= limit { throw SourceError.large }
    data.append(byte)
  }
  return data
}
struct Hub: Codable, Equatable {
  var root: URL, token: String
  func call<T: Decodable>(_ route: String, _ body: [String: String]? = nil) async throws -> T {
    try JSONDecoder().decode(
      T.self,
      from: await fetch(root.appendingPathComponent("v1/" + route), token: token, body: body))
  }
  func send(_ route: String, _ body: [String: String]) async throws {
    let _: [String: String] = try await call(route, body)
  }
  func lease(_ id: String) async throws -> (URL, String) {
    let result: [String: String] = try await call("lease", ["id": id])
    guard let path = result["path"], let lease = result["lease"] else { throw SourceError.invalid }
    return (root.appendingPathComponent(path), lease)
  }
}
struct Profile: Codable {
  var favorites = ["San Francisco 49ers", "Oregon Ducks"], order = sports, blocked = Set<String>(),
    approved = Set<String>(), preferred = Set<String>(), reminders = Set<String>()
  var recent = [String](), saved = [String](), spoilers = true, demo = false, patience = Patience(),
    resume = [String: Double]()
}
struct SyncData: Decodable {
  var catalog: Catalog, favorites: [String], order: [String], revision: Int, send: String?
}
func demoCatalog() -> Catalog {
  var out = Catalog()
  let kickoff = floor(utc / 3600) * 3600
  for (n, title) in [
    "NFL: San Francisco 49ers vs Seattle Seahawks", "NCAA Football: Oregon Ducks vs Stanford",
    "NBA: Portland vs Miami", "Golf: Pacific Open • Round 2",
  ].enumerated() {
    let id = "demo\(n+1)"
    out.channels.append(
      Channel(
        id: id, account: id, name: "Demo \(n+1)", guide: id, group: "Synthetic", url: "",
        kind: "demo", limit: 4))
    var event = Event.guide(
      title: title, category: "Demo", channel: id, start: kickoff, end: kickoff + 7200, now: utc)
    event.coverage = .demo
    event.id = id
    out.events.append(event)
  }
  return out
}

actor PublicSports {
  private var catalog = Catalog(), validUntil = 0.0
  private var refreshTask: Task<Catalog, Error>?
  func refresh() async throws -> Catalog {
    if validUntil > utc { return catalog }
    if let refreshTask { return try await refreshTask.value }
    let previous = catalog.channels
    let task = Task { () throws -> Catalog in
      let region = Locale.current.region?.identifier ?? "US"
      let parts = await withTaskGroup(of: (Discovery.Directory, [Channel]).self) { group in
        var results = [Discovery.Directory: [Channel]]()
        var pending = Discovery.Directory.allCases.makeIterator()
        func next() {
          guard let directory = pending.next() else { return }
          group.addTask {
            do {
              let data = try await fetch(directory.address, limit: 5_000_000, timeout: 9)
              return (
                directory,
                try Discovery.channels(
                  String(decoding: data, as: UTF8.self), region: region, directory: directory)
              )
            } catch { return (directory, []) }
          }
        }
        for _ in 0..<3 { next() }
        for await (key, rows) in group {
          results[key] = rows
          next()
        }
        return results
      }
      guard parts.values.contains(where: { !$0.isEmpty }) else { throw SourceError.unavailable }
      var complete = parts
      for directory in Discovery.Directory.allCases where parts[directory]?.isEmpty == true {
        complete[directory] = previous.filter { $0.group == directory.label }
      }
      let channels = Discovery.combine(complete, region: region)
      guard !channels.isEmpty else { throw SourceError.invalid }
      return Catalog(channels: channels)
    }
    refreshTask = task
    defer { refreshTask = nil }
    let fresh = try await task.value
    catalog = fresh
    validUntil = utc + 3500
    return fresh
  }
  func guide() async throws -> [Event] {
    if !catalog.events.isEmpty { return catalog.events }
    let data = try await fetch(Discovery.guide, limit: 10_000_000)
    let events = try Discovery.programs(data, for: catalog.channels, now: utc)
    catalog.events = events
    return events
  }
}
