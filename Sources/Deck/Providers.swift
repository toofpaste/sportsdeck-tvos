import CZlib
import Foundation

#if canImport(FoundationXML)
  import FoundationXML
#endif
enum SourceError: Error { case invalid, large, unsupported, unauthorized, unavailable, capacity }
func mediaURL(_ value: String, base: URL? = nil) -> URL? {
  guard let url = URL(string: value, relativeTo: base)?.absoluteURL,
    ["http", "https"].contains(url.scheme?.lowercased()), url.host != nil, url.user == nil,
    url.password == nil
  else { return nil }
  return url
}
func expand(_ data: Data, limit: Int = 24_000_000) throws -> Data {
  guard data.count <= limit else { throw SourceError.large }
  guard data.starts(with: [31, 139]) else { return data }
  var stream = z_stream()
  guard inflateInit2_(&stream, 31, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
    throw SourceError.invalid
  }
  defer { inflateEnd(&stream) }
  return try data.withUnsafeBytes { input in
    stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: Bytef.self).baseAddress)
    stream.avail_in = UInt32(data.count)
    var out = Data()
    var block = [UInt8](repeating: 0, count: 32768)
    while true {
      let result = block.withUnsafeMutableBufferPointer { buffer -> Int32 in
        stream.next_out = buffer.baseAddress
        stream.avail_out = UInt32(buffer.count)
        return inflate(&stream, Z_NO_FLUSH)
      }
      out.append(contentsOf: block.prefix(32768 - Int(stream.avail_out)))
      guard out.count <= limit else { throw SourceError.large }
      if result == Z_STREAM_END { return out }
      guard result == Z_OK else { throw SourceError.invalid }
    }
  }
}
struct HLS {
  var target: Double?, part: Double?, ended = false, master = false, edge = ""
  init(_ text: String) throws {
    let lines = text.components(separatedBy: .newlines).map(\.clean).filter { !$0.isEmpty }
    guard lines.first == "#EXTM3U", !text.lowercased().contains("<html") else {
      throw SourceError.invalid
    }
    var seq = 0
    var count = 0
    var info = false
    var range = ""
    var discontinuity = 0
    for l in lines {
      let v = String(l.drop(while: { $0 != ":" }).dropFirst())
      if l.hasPrefix("#EXT-X-TARGETDURATION:") { target = Double(v) }
      if l.hasPrefix("#EXT-X-PART-INF:PART-TARGET=") { part = Double(v.dropFirst(12)) }
      if l.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") { seq = Int(v) ?? 0 }
      if l.hasPrefix("#EXT-X-BYTERANGE:") { range = v }
      if l == "#EXT-X-DISCONTINUITY" { discontinuity += 1 }
      if l == "#EXT-X-ENDLIST" { ended = true }
      if l.hasPrefix("#EXT-X-STREAM-INF:") {
        master = true
        info = true
      }
      if l.hasPrefix("#EXTINF:") { info = true }
      if l.hasPrefix("#EXT-X-PART:"), l.contains("URI=") { edge = key("\(seq):\(count):" + l) }
      if info && !l.hasPrefix("#") {
        guard mediaURL(l, base: URL(string: "https://sample.invalid/")) != nil else {
          throw SourceError.invalid
        }
        info = false
        count += 1
        edge = key(
          "\(seq.addingReportingOverflow(count).partialValue):\(discontinuity):\(range):"
            + l.components(separatedBy: "?")[0])
      }
    }
    guard !edge.isEmpty, master || (target ?? 0) > 0 else { throw SourceError.invalid }
  }
  var staleAfter: Double {
    if let part { return max(6, min(18, 6 * part)) }
    return max(18, min(90, (target ?? 6) * 3))
  }
}
struct Tracker {
  var edge = "", changed = 0.0
  mutating func frozen(_ list: HLS, at now: Double) -> Bool {
    if edge != list.edge {
      edge = list.edge
      changed = now
    }
    return !list.ended && !list.master && now - changed >= list.staleAfter
  }
}
enum Playlist {
  static func declaredGuide(_ text: String, base: URL) -> URL? {
    guard base.scheme == "https",
      let first = text.prefix(8192).split(whereSeparator: \.isNewline).first,
      first.hasPrefix("#EXTM3U")
    else { return nil }
    let header = String(first)
    for key in ["x-tvg-url", "url-tvg"] {
      guard let prefix = header.range(of: " " + key + "=\"", options: .caseInsensitive) else {
        continue
      }
      let tail = header[prefix.upperBound...]
      guard let end = tail.firstIndex(of: "\"") else { continue }
      for raw in tail[..<end].split(separator: ",") {
        guard let url = mediaURL(String(raw).clean, base: base), url.scheme == "https",
          url.host?.lowercased() == base.host?.lowercased(), url.port == base.port
        else { continue }
        return url
      }
    }
    return nil
  }
  static func parse(_ text: String, account: String, base: URL?, limit: Int = 1) throws -> [Channel]
  {
    if text.contains("#EXT-X-TARGETDURATION:") || text.contains("#EXT-X-STREAM-INF:") {
      _ = try HLS(text)
      guard let base else { throw SourceError.invalid }
      return [
        Channel(
          id: key(account), account: account, name: "Live stream", guide: "", group: "Live",
          url: base.absoluteString, limit: limit)
      ]
    }
    let regex = try NSRegularExpression(pattern: #"([\w-]+)\s*=\s*("[^"]*"|'[^']*'|[^\s,]+)"#)
    var seen = Set<String>()
    var rows = [Channel]()
    var attrs = [String: String]()
    var name = ""
    var group = ""
    for raw in text.split(whereSeparator: \.isNewline) {
      let l = String(raw).clean
      if l.hasPrefix("#EXTINF:") {
        attrs = [:]
        group = ""
        var quoted = false
        name = ""
        for i in l.indices {
          if l[i] == "\"" { quoted.toggle() }
          if !quoted && l[i] == "," {
            name = String(l[l.index(after: i)...]).clean
            break
          }
        }
        let s = l as NSString
        for m in regex.matches(in: l, range: NSRange(location: 0, length: s.length)) {
          attrs[s.substring(with: m.range(at: 1)).lowercased()] = s.substring(with: m.range(at: 2))
            .trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
        }
      } else if l.hasPrefix("#EXTGRP:") {
        group = String(l.dropFirst(8))
      } else if !l.hasPrefix("#"), let u = mediaURL(l, base: base) {
        let guide = attrs["tvg-id"] ?? attrs["tvg-name"] ?? name
        let id = key([account, guide, name, u.host ?? "", u.path].joined(separator: "|"))
        if seen.insert(id).inserted {
          rows.append(
            Channel(
              id: id, account: account,
              name: name.isEmpty ? attrs["tvg-name"] ?? "Channel \(rows.count+1)" : name,
              guide: guide, group: attrs["group-title"] ?? group, url: u.absoluteString,
              limit: limit, language: attrs["tvg-language"] ?? "",
              country: attrs["tvg-country"] ?? "", catchup: attrs["catchup-source"] ?? "",
              logo: attrs["tvg-logo"] ?? ""))
        }
        attrs = [:]
        name = ""
        group = ""
        if rows.count >= 25000 { break }
      }
    }
    guard !rows.isEmpty else { throw SourceError.invalid }
    return rows
  }
}
final class XMLGuide: NSObject, XMLParserDelegate {
  var map: [String: [Channel]], events: [Event] = [], now: Double
  private var attrs = [String: String](), fields = [String: String](), text = ""
  private let formatter = DateFormatter()
  init(_ channels: [Channel], now: Double) {
    self.now = now
    map = Dictionary(grouping: channels.filter { !$0.guide.isEmpty }, by: \.guide)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
  }
  func read(_ bytes: Data, limit: Int = 24_000_000) throws -> [Event] {
    let data = try expand(bytes, limit: limit)
    guard !data.contains(0), let xml = String(data: data, encoding: .utf8),
      !xml.contains("<!ENTITY"), !xml.contains("<!DOCTYPE")
    else { throw SourceError.invalid }
    let p = XMLParser(stream: InputStream(data: data))
    p.shouldResolveExternalEntities = false
    p.delegate = self
    guard p.parse() else { throw p.parserError ?? SourceError.invalid }
    return events
  }
  func date(_ value: String?) -> Double? {
    guard let value else { return nil }
    formatter.dateFormat = value.count == 14 ? "yyyyMMddHHmmss" : "yyyyMMddHHmmss Z"
    return formatter.date(from: value)?.timeIntervalSince1970
  }
  func parser(
    _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
    qualifiedName: String?, attributes attributeDict: [String: String]
  ) {
    if elementName == "previously-shown" { fields["replay"] = "true" }
    if elementName == "programme" {
      attrs = attributeDict
      fields = [:]
    }
    text = ""
  }
  func parser(_ parser: XMLParser, foundCharacters string: String) {
    if text.count < 2048 { text += string }
  }
  func parser(
    _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
    qualifiedName: String?
  ) {
    if ["title", "category", "sub-title", "episode-num"].contains(elementName)
      && fields[elementName] == nil
    {
      fields[elementName] = text.clean
    }
    guard elementName == "programme", let channels = map[attrs["channel"] ?? ""],
      let title = fields["title"], let start = date(attrs["start"]), let end = date(attrs["stop"]),
      end > start, end > now - 86400, start < now + 604800
    else { return }
    for channel in channels {
      var event = Event.guide(
        title: title, category: fields["category"] ?? channel.group, channel: channel.id,
        start: start, end: end, now: now,
        detail: [fields["sub-title"], fields["episode-num"]].compactMap { $0 }.joined(
          separator: " "))
      if fields["replay"] != nil { event.coverage = .replay }
      if channel.kind == "tunarr" { event.coverage = .personal }
      events.append(event)
      if events.count > 50000 {
        parser.abortParsing()
        return
      }
    }
  }
}
