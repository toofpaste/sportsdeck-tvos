import Foundation

enum Discovery {
  static let playlist = URL(string: "https://iptv-org.github.io/iptv/categories/sports.m3u")!
  static let guide = URL(string: "https://epg.kanya.io/us/guide.xml.gz")!
  static func channels(_ input: String, region: String = "US") throws -> [Channel] {
    let raw = try Playlist.parse(input, account: "public-sports", base: playlist, limit: 4)
    let allowed = raw.compactMap { source -> Channel? in
      guard let u = mediaURL(source.url), let host = u.host?.lowercased(), u.scheme == "https",
        host.contains("."), host.last?.isNumber == false, !host.hasSuffix(".local"),
        !host.hasSuffix(".internal"), !host.hasSuffix(".localhost"),
        !source.name.lowercased().contains("[not 24/7]") || !source.guide.isEmpty
      else { return nil }
      var c = source
      c.kind = "public"
      c.domain = host
      c.account = "public-" + key(host)
      c.country = String(c.guide.split(separator: "@").first?.split(separator: ".").last ?? "")
        .uppercased()
      c.group = "Public sports"
      c.logo = ""
      c.catchup = ""
      c.name = c.name.replacingOccurrences(
        of: #" \([0-9]+p\)"#, with: "", options: .regularExpression)
      return c
    }
    func order(_ c: Channel) -> Int {
      (c.country == region ? 0 : c.country == "US" ? 4 : 8) + (c.name.contains("[") ? 2 : 0)
        + (c.url.contains(".m3u8") ? 0 : 1)
    }
    return allowed.sorted { a, b in order(a) == order(b) ? a.name < b.name : order(a) < order(b) }
  }
  static func programs(_ data: Data, for channels: [Channel], now: Double) throws -> [Event] {
    let names = Dictionary(channels.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    return try XMLGuide(channels, now: now).read(data, limit: 64_000_000).map { e in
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
