import Foundation

enum Discovery {
  static let playlist = URL(string: "https://iptv-org.github.io/iptv/categories/sports.m3u")!
  static let guide = URL(string: "https://epg.kanya.io/us/guide.xml.gz")!
  enum Directory: String, CaseIterable {
    case sports, us, free, tdt, kodi, it, world
    var address: URL {
      switch self {
      case .sports: return Discovery.playlist
      case .us: return URL(string: "https://iptv-org.github.io/iptv/countries/us.m3u")!
      case .world: return URL(string: "https://iptv-org.github.io/iptv/index.m3u")!
      case .free:
        return URL(string: "https://raw.githubusercontent.com/Free-TV/IPTV/master/playlist.m3u8")!
      case .tdt: return URL(string: "https://www.tdtchannels.com/lists/tv.m3u8")!
      case .kodi:
        return URL(
          string:
            "https://raw.githubusercontent.com/jnk22/kodinerds-iptv/master/iptv/kodi/kodi_tv.m3u")!
      case .it:
        return URL(
          string: "https://raw.githubusercontent.com/Tundrak/IPTV-Italia/main/iptvitaplus.m3u")!
      }
    }
    var label: String {
      switch self {
      case .sports: return "Public sports"
      case .us: return "US affiliates"
      case .world: return "World sports"
      case .free: return "Free-TV"
      case .tdt: return "TDTChannels"
      case .kodi: return "Kodinerds"
      case .it: return "IPTV Italia"
      }
    }
  }
  static let sportTags = try! NSRegularExpression(
    pattern:
      #"(?i)sports?|deportes?|desporto|futbol|futsal|football|basketball|baseball|tennis|hockey|cricket|rugby|motorsport|nascar|racing|wrestling|boxing|red ?zone|\b(nfl|nba|wnba|nhl|mlb|golf|soccer|espn|mma|pga|ufc|fifa|uefa|f1|ncaa)\b"#
  )
  static func sportsText(_ text: String) -> Bool {
    sportTags.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
  }

  static func channels(_ input: String, region: String = "US", directory: Directory = .sports)
    throws -> [Channel]
  {
    // Preselect relevant entries before doing full playlist parsing on very large indexes.
    var selected = "#EXTM3U\n"
    var line: String?
    for record in input.split(whereSeparator: \.isNewline) {
      if record.hasPrefix("#EXTINF:") {
        line = nil
        let value = String(record)
        guard let comma = value.lastIndex(of: ","),
          !value.lowercased().contains("group-title=\"adult")
        else { continue }
        let name = String(value[value.index(after: comma)...])
        switch directory {
        case .sports: break
        case .us:
          guard
            name.range(
              of: #"(?i)^(ABC|FOX|NBC|CBS|CW|KJZZ|KUNP|MNMT|Monumental Sports Network)\b"#,
              options: .regularExpression) != nil,
            name.range(
              of: #"(?i)news|weather|business|local now|soul|kids|crime|movies"#,
              options: .regularExpression) == nil
          else { continue }
        default:
          let group =
            value.components(separatedBy: "group-title=\"").dropFirst().first?.split(
              separator: "\""
            ).first.map(String.init) ?? ""
          guard sportsText(name + " " + group), !group.lowercased().contains("radio"),
            !name.lowercased().contains("radio")
          else { continue }
        }
        line = value
      } else if !record.hasPrefix("#"), let header = line {
        if record.hasPrefix("https://") {
          selected += header + "\n" + record + "\n"
        }
        line = nil
      }
    }
    let raw = try Playlist.parse(
      selected, account: "public-sports", base: directory.address, limit: 4)
    let allowed = raw.compactMap { source -> Channel? in
      guard let u = mediaURL(source.url), let host = u.host?.lowercased(), u.scheme == "https",
        host.contains("."), host.last?.isNumber == false,
        !["mpd", "ts", "flv", "mkv", "mp3", "aac"].contains(u.pathExtension.lowercased()),
        !["youtube.com", "www.youtube.com", "youtu.be"].contains(host), !host.hasSuffix(".local"),
        !host.hasSuffix(".internal"), !host.hasSuffix(".localhost"),
        !source.name.lowercased().contains("[not 24/7]") || !source.guide.isEmpty
      else { return nil }
      var c = source
      c.kind = "public"
      c.domain = host
      c.account = "public-" + key(host)
      let country = String(c.guide.split(separator: "@").first?.split(separator: ".").last ?? "")
        .uppercased()
      if c.country.isEmpty {
        c.country =
          directory == .tdt ? "ES" : directory == .it ? "IT" : country.count == 2 ? country : ""
      }
      c.group = directory.label
      c.logo = ""
      c.catchup = ""
      c.name = c.name.replacingOccurrences(
        of: #" \([0-9]+p\)"#, with: "", options: .regularExpression)
      return c
    }
    return ranked(allowed, region: region)
  }
  static func combine(_ parts: [Directory: [Channel]], region: String) -> [Channel] {
    var urls = Set<String>()
    var ids = Set<String>()
    var result = [Channel]()
    for dir in Directory.allCases.filter({ $0 != .us }) + [.us] {
      for row in parts[dir] ?? [] {
        guard urls.insert(row.url).inserted, ids.insert(row.id).inserted else { continue }
        result.append(row)
      }
    }
    return ranked(result, region: region)
  }
  private static func ranked(_ allowed: [Channel], region: String) -> [Channel] {
    func order(_ c: Channel) -> Int {
      if c.group == Directory.us.label { return 20 }
      return (c.country == region ? 0 : c.country == "US" ? 4 : 8) + (c.name.contains("[") ? 2 : 0)
        + (c.url.contains(".m3u8") ? 0 : 1)
    }
    return allowed.sorted { a, b in order(a) == order(b) ? a.name < b.name : order(a) < order(b) }
  }
  static func programs(_ data: Data, for channels: [Channel], now: Double) throws -> [Event] {
    let names = Dictionary(channels.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    let affiliates = Set(channels.filter { $0.group == Directory.us.label }.map(\.id))
    return try XMLGuide(channels, now: now).read(data, limit: 64_000_000).compactMap {
      e -> Event? in
      if affiliates.contains(e.channel) && !sportsText(e.title + " " + e.league + " " + e.stage) {
        return nil
      }
      var result = e
      let text = (e.title + " " + e.stage).norm
      let labels = [
        ("wnba", "WNBA"), ("mlb", "MLB"), ("nba", "NBA"), ("nhl", "NHL"), ("nfl", "NFL"),
        ("golf", "Golf"), ("tennis", "Tennis"), ("soccer", "Soccer"), ("nascar", "Motorsports"),
        ("formula 1", "Motorsports"), ("indycar", "Motorsports"), ("rugby", "Rugby"),
        ("cricket", "Cricket"), ("boxing", "Combat Sports"), ("mma", "Combat Sports"),
      ]
      if let pair = labels.first(where: { (" " + text + " ").contains(" " + $0.0 + " ") }) {
        result.sport = pair.1
      }
      if e.league == "Public sports" || e.league == "Sports" {
        result.league = names[e.channel] ?? "Public sports"
      }
      // The same XMLTV record can appear on more than one stream variant.
      if let c = channels.first(where: { $0.id == e.channel }), !c.guide.isEmpty {
        result.external =
          "xmltv:" + key(c.guide + "|" + String(e.start) + "|" + e.title + "|" + e.stage)
      }
      return result
    }
  }
}

// A positive check means a readable HLS media playlist, not a guarantee of video decoding.
enum NativeCheck {
  static func variant(_ text: String, at base: URL) -> URL? {
    var expecting = false
    for raw in text.split(whereSeparator: \.isNewline) {
      let row = String(raw).clean
      if row.hasPrefix("#EXT-X-STREAM-INF:") {
        expecting = true
      } else if expecting && !row.hasPrefix("#") {
        expecting = false
        if let next = mediaURL(row, base: base), next.scheme == "https",
          next.host?.lowercased() == base.host?.lowercased(), next.port == base.port,
          next != base
        {
          return next
        }
      }
    }
    return nil
  }
  static func media(_ text: String) -> Bool {
    guard let playlist = try? HLS(text), !playlist.master, !playlist.ended,
      !text.contains("#EXT-X-GAP"), !text.contains("KEYFORMAT=\"com.apple.streamingkeydelivery\"")
    else { return false }
    return true
  }
  static func failureMessage(status: Int, code: Int?) -> String {
    switch status {
    case 401, 403, 451: return "Provider denied access (HTTP \(status))"
    case 404, 410: return "Stream link expired or missing (HTTP \(status))"
    case 429: return "Provider connection limit reached"
    case 500...599: return "Provider unavailable (HTTP \(status))"
    default: break
    }
    switch code {
    case -1022: return "Secure connection required"
    case -1001: return "Connection timed out"
    case -1003, -1004, -1009: return "Cannot reach stream host"
    case -11828, -11829, -11833, -11838: return "Unsupported media format"
    default: return "Could not start this feed"
    }
  }
}
