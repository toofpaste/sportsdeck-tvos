import Foundation

// EmbedSE exposes HTML players. Keep them outside Catalog.channels, which feeds AVPlayer.
struct MatchServer: Identifiable, Hashable {
  let id: String
  let name: String
  let language: String
  let state: String
  let number: Int
  var label: String {
    [name, language.uppercased(), state.capitalized].filter { !$0.isEmpty }.joined(separator: " • ")
  }
}

struct WebMatch: Identifiable, Hashable {
  let id: String
  let event: Event
  let total: Int
  let online: Int
  var servers = [MatchServer]()
  var redZone: Bool { event.coverage == .whiparound }
  func available(_ now: Double) -> Bool {
    event.current(now) && total > 0
  }
  func sameFixture(_ other: Event) -> Bool {
    guard other.league == event.league, other.coverage == event.coverage,
      abs(other.start - event.start) <= 900, other.stage.isEmpty, other.division.isEmpty
    else { return false }
    if other.id == event.id { return other.participants == event.participants }
    guard event.participants.count == 2, other.participants.count == 2 else { return false }
    if let board = other.board {
      return board.recognizes(event.participants, aliases: [:])
    }
    return Set(event.participants.map(\.norm)) == Set(other.participants.map(\.norm))
  }
}

struct WebSchedule {
  var byEvent = [String: WebMatch]()
  var additions = [Event]()
  var redZone: WebMatch?

  init(_ matches: [WebMatch] = [], alongside listings: [Event] = [], now: Double = 0) {
    let leagues = Dictionary(
      grouping: listings.filter {
        $0.coverage == .full && $0.participants.count == 2 && $0.end > now
      }, by: \.league)
    for match in matches where match.event.end > now && now - match.event.updated < 300 {
      if match.redZone {
        if redZone == nil || (match.available(now) && redZone?.available(now) == false) {
          redZone = match
        }
        continue
      }
      let rows = leagues[match.event.league, default: []].filter(match.sameFixture)
      if rows.isEmpty {
        additions.append(match.event)
        byEvent[match.event.id] = match
      } else {
        for row in rows where byEvent[row.id] == nil {
          byEvent[row.id] = match
        }
      }
    }
  }
}

enum EmbedSE {
  static let root = URL(string: "https://api.embedse.com/v1/matches")!
  static func validID(_ id: String) -> Bool {
    !id.isEmpty && id.utf8.count <= 80
      && id.utf8.allSatisfy {
        (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
          || $0 == 45 || $0 == 95
      }
  }
  static func player(_ id: String, server: Int? = nil) -> URL? {
    guard validID(id) else { return nil }
    if let server, !(1...999).contains(server) { return nil }
    return URL(string: "https://embedse.com/m/" + id + (server.map { "/\($0)" } ?? ""))
  }

  private static func section(_ row: [String: Any]) -> String {
    let slug = (row["category_slug"] as? String ?? "").lowercased()
    let sport = (row["sport"] as? String ?? "").lowercased()
    switch slug {
    case "nfl", "nba", "wnba", "mlb", "nhl": return slug.uppercased()
    case "cfb", "ncaaf": return "NCAA Football"
    case "ncaab", "ncaam": return "NCAA Basketball • Men"
    case "ncaaw": return "NCAA Basketball • Women"
    case "ufc", "boxing", "mma": return "Combat Sports"
    default:
      let named = (row["league"] as? String ?? "").uppercased()
      if ["NFL", "NBA", "WNBA", "MLB", "NHL"].contains(named) { return named }
      let map = [
        "soccer": "Soccer", "combat": "Combat Sports", "golf": "Golf", "tennis": "Tennis",
        "racing": "Motorsports", "rugby": "Rugby", "cricket": "Cricket",
      ]
      return map[slug] ?? map[sport] ?? "Other Sports"
    }
  }

  static func parse(_ data: Data, now: Double, detail: WebMatch? = nil) throws -> [WebMatch] {
    guard data.count <= 3_000_000,
      let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      root["ok"] as? Bool == true, let stamp = root["updated_at"] as? Double,
      stamp <= now + 120, now - stamp < 300
    else { throw SourceError.invalid }
    let rows: [Any]
    if let detail {
      guard let item = root["match"] as? [String: Any], item["id"] as? String == detail.id else {
        throw SourceError.invalid
      }
      rows = [item]
    } else {
      guard let list = root["matches"] as? [Any], list.count <= 4000 else {
        throw SourceError.invalid
      }
      rows = list
    }
    var matches = [WebMatch]()
    var seen = Set<String>()
    for case let row as [String: Any] in rows {
      guard let id = row["id"] as? String, validID(id), !seen.contains(id),
        let title = (row["title"] as? String)?.clean, !title.isEmpty, title.count <= 240,
        let status = row["status"] as? String, ["live", "upcoming"].contains(status),
        let start = row["start"] as? Double, let finish = row["end"] as? Double,
        abs(start - now) <= 31 * 86400, finish > start, finish - start < 7 * 86400,
        let total = row["streams_count"] as? Int, (0...999).contains(total),
        let online = row["online_streams"] as? Int, (0...total).contains(online),
        total == 0 || row["embed_url"] as? String == player(id)?.absoluteString
      else { continue }
      let league = section(row)
      let sides = ["away", "home"].compactMap { (row[$0] as? String)?.clean }.filter {
        !$0.isEmpty && $0.count <= 100 && $0.norm != "tbd"
      }
      let teams = sides.count == 2 && sides[0].norm != sides[1].norm ? sides : []
      let zone = RedZone.named(title) && (league == "NFL" || title.norm.contains("nfl"))
      if title.norm.replacingOccurrences(of: "red zone", with: "redzone").contains("redzone")
        && !zone
      {
        continue
      }
      let label = zone ? "NFL RedZone" : teams.isEmpty ? title : teams.joined(separator: " at ")
      let event = Event(
        id: "embedse:" + id, title: label, league: zone ? "NFL" : league,
        start: start, end: status == "live" ? max(finish, stamp + 300) : finish,
        channel: "", coverage: zone ? .whiparound : .full, participants: zone ? [] : teams,
        external: "embedse:" + id, status: status, sport: zone ? "NFL" : league, updated: stamp)
      var match = WebMatch(id: id, event: event, total: total, online: online)
      if let detail {
        guard detail.sameFixture(event), event.status == "live" else {
          throw SourceError.unavailable
        }
        var used = Set<Int>()
        for case let stream as [String: Any] in row["streams"] as? [Any] ?? [] {
          guard let sid = stream["id"] as? String, validID(sid),
            let number = stream["server"] as? Int, (1...999).contains(number),
            let name = stream["name"] as? String, !name.isEmpty, name.count <= 80,
            let state = stream["status"] as? String, ["online", "idle", "offline"].contains(state),
            stream["embed_url"] as? String == player(id, server: number)?.absoluteString,
            !match.servers.contains(where: { $0.id == sid }), used.insert(number).inserted
          else { continue }
          match.servers.append(
            MatchServer(
              id: sid, name: name,
              language: String((stream["language"] as? String ?? "").prefix(10)),
              state: state, number: number))
        }
        match.servers.sort {
          ($0.state == "online" ? 0 : 1, $0.number) < ($1.state == "online" ? 0 : 1, $1.number)
        }
      }
      seen.insert(id)
      matches.append(match)
    }
    return matches
  }

  static func retryDelay(_ header: String?, now: Double) -> Double {
    guard let header else { return 60 }
    if let seconds = Double(header), seconds.isFinite { return max(60, seconds) }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
    return max(60, (formatter.date(from: header)?.timeIntervalSince1970 ?? now) - now)
  }
}

extension WebMatch {
  var serverSummary: String {
    if total == 0 { return "Awaiting servers" }
    return "\(online) of \(total) servers online"
  }
  func page(_ server: MatchServer? = nil) -> URL? {
    if let server, !servers.contains(server) || server.state == "offline" { return nil }
    guard EmbedSE.player(id, server: server?.number) != nil else { return nil }
    return URL(
      string: "https://toofpaste.github.io/sportsdeck-tvos/#" + id
        + (server.map { "/\($0.number)" } ?? ""))
  }

  #if DEBUG
    static func fixture(now: Double) -> WebMatch {
      let event = Event(
        id: "embedse:fixture", title: "North Stars at City Waves", league: "NBA",
        start: now - 600, end: now + 3600, channel: "",
        participants: ["North Stars", "City Waves"],
        external: "embedse:fixture", status: "live", sport: "NBA", updated: now)
      return WebMatch(
        id: "fixture", event: event, total: 2, online: 2,
        servers: [
          MatchServer(id: "away", name: "Stars", language: "en", state: "online", number: 1),
          MatchServer(id: "home", name: "Waves", language: "en", state: "online", number: 2),
        ])
    }
  #endif
}
