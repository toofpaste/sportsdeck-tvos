import Foundation

/// Public schedule metadata only. Broadcast names are never player URLs or proof of coverage.
struct GameListing: Codable, Hashable {
  let day: String
  var networks: [String]
  let teamNames: [[String]]
  var regularSeason = false
  var watch: String? = nil

  func recognizes(_ pair: [String], aliases: [String: String]) -> Bool {
    guard pair.count == 2, teamNames.count == 2 else { return false }
    let names = pair.map { aliases[$0.norm]?.norm ?? $0.norm }
    guard names[0] != names[1] else { return false }
    return (teamNames[0].contains(names[0]) && teamNames[1].contains(names[1]))
      || (teamNames[0].contains(names[1]) && teamNames[1].contains(names[0]))
  }
}

enum Scoreboard {
  enum League: String, CaseIterable {
    case nba, nfl, mlb, nhl
    var name: String { rawValue.uppercased() }
    var path: String {
      switch self {
      case .nba: "basketball/nba"
      case .nfl: "football/nfl"
      case .mlb: "baseball/mlb"
      case .nhl: "hockey/nhl"
      }
    }
  }
  // ESPN's one-day scoreboard keys games by the US Eastern calendar, even after UTC midnight.
  static func days(at now: Double) -> [String] {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let date = Date(timeIntervalSince1970: now)
    let offsets = calendar.component(.hour, from: date) < 5 ? [0, -1, 1] : [0, 1]
    return offsets.compactMap { offset in
      guard let d = calendar.date(byAdding: .day, value: offset, to: date) else { return nil }
      let parts = calendar.dateComponents([.year, .month, .day], from: d)
      return String(format: "%04d%02d%02d", parts.year!, parts.month!, parts.day!)
    }
  }

  static func endpoint(_ day: String, league: League) -> URL {
    URL(
      string: "https://site.api.espn.com/apis/site/v2/sports/\(league.path)/scoreboard?dates=\(day)"
    )!
  }

  private struct Board: Decodable {
    struct League: Decodable { let slug: String }
    let leagues: [League]
    let events: [Game]
  }
  private struct Game: Decodable {
    struct Status: Decodable {
      struct State: Decodable {
        let state, name: String
        let completed: Bool?
      }
      let type: State
    }
    struct Competition: Decodable {
      struct Competitor: Decodable {
        struct Team: Decodable {
          let displayName, name, abbreviation, location: String?
        }
        let homeAway: String?
        let team: Team?
      }
      struct Network: Decodable { let names: [String]? }
      let competitors: [Competitor]?
      let broadcasts: [Network]?
    }
    struct Season: Decodable { let type: Int? }
    let season: Season?
    let id, date: String?
    let competitions: [Competition]?
    let status: Status?
  }

  static func parse(_ data: Data, day: String, now: Double, league: League = .nba) throws -> [Event]
  {
    let board = try JSONDecoder().decode(Board.self, from: data)
    guard board.leagues.contains(where: { $0.slug == league.rawValue }), board.events.count <= 50
    else {
      throw SourceError.invalid
    }
    let iso = ISO8601DateFormatter()
    let minute = DateFormatter()
    minute.locale = Locale(identifier: "en_US_POSIX")
    minute.timeZone = TimeZone(secondsFromGMT: 0)
    minute.dateFormat = "yyyy-MM-dd'T'HH:mmXXXXX"
    var seen = Set<String>()
    var result = [Event]()
    for game in board.events {
      guard let code = game.id, !code.isEmpty, code.count <= 24, code.allSatisfy(\.isNumber),
        let stamp = game.date, let date = iso.date(from: stamp) ?? minute.date(from: stamp),
        let state = game.status?.type, let competition = game.competitions?.first,
        let sides = competition.competitors, sides.count == 2,
        let away = sides.first(where: { $0.homeAway == "away" })?.team,
        let home = sides.first(where: { $0.homeAway == "home" })?.team,
        let a = away.displayName?.clean, let b = home.displayName?.clean,
        !a.isEmpty, !b.isEmpty, a.norm != b.norm, a.count <= 80, b.count <= 80,
        ![a.norm, b.norm].contains("tbd"), seen.insert(code).inserted
      else { continue }
      let start = date.timeIntervalSince1970
      let status: String
      switch state.name {
      case "STATUS_CANCELED", "STATUS_CANCELLED": status = "cancelled"
      case "STATUS_POSTPONED": status = "postponed"
      case "STATUS_DELAYED", "STATUS_RAIN_DELAY", "STATUS_SUSPENDED": status = "delayed"
      default:
        if state.state == "post" || state.completed == true {
          status = "final"
        } else if state.state == "in" {
          status = "live"
        } else if state.state == "pre" {
          status = "scheduled"
        } else {
          continue
        }
      }
      // Use provider status through overtime. The estimate only bounds cached listings.
      let end =
        status == "final"
        ? now : max(start + (league == .nfl ? 4 : 3) * 3600, status == "live" ? now + 900 : start)
      let id = "espn:" + league.rawValue + ":" + code
      var networks = [String]()
      for network in (competition.broadcasts ?? []).flatMap({ $0.names ?? [] }).map(\.clean) {
        if !network.isEmpty && network.count <= 60 && !networks.contains(network) {
          networks.append(network)
        }
      }
      let aliases = [away, home].map { team in
        [team.displayName, team.name, team.abbreviation, team.location].compactMap {
          value -> String? in
          guard let name = value?.norm, !["", "la", "los angeles", "ny", "tbd"].contains(name)
          else {
            return nil
          }
          return name
        }
      }
      let listing = GameListing(
        day: day, networks: networks, teamNames: aliases, regularSeason: game.season?.type == 2)
      result.append(
        Event(
          id: id, title: a + " at " + b, league: league.name, start: start, end: end,
          channel: "", participants: [a, b], external: id, status: status,
          sport: league.name, updated: now, board: listing))
    }
    if result.isEmpty && !board.events.isEmpty { throw SourceError.invalid }
    return result
  }

  static func merge(
    _ current: [Event], replacing day: String, with incoming: [Event], now: Double,
    league: League = .nba
  )
    -> [Event]
  {
    let days = days(at: now)
    let replaced = Set(incoming.map(\.id))
    let retained = current.filter { row in
      guard let prior = row.board?.day else { return false }
      return (prior != day || row.league != league.name) && days.contains(prior)
        && !replaced.contains(row.id)
    }
    return (retained + incoming).sorted { $0.start < $1.start }
  }
}

extension Event {
  var viewingPage: String? {
    switch league {
    case "NBA": return board?.watch ?? board.map { NBAWatch.page($0.day).absoluteString }
    case "NFL": return "https://www.nfl.com/ways-to-watch"
    case "MLB": return "https://www.mlb.com/live-stream-games"
    case "NHL": return "https://www.nhl.com/info/how-to-watch"
    default: return nil
    }
  }
  var networkLabel: String {
    (board?.networks ?? []).map { $0 == "MNMT" ? "Monumental Sports Network (MNMT)" : $0 }
      .joined(separator: "  •  ")
  }

  /// A schedule may describe the same event as a guide. Keep the original guide row for
  /// playback, quarantine, recording and Guide, and show one matchup in event lists.
  func scheduleMatch(_ guide: Event, aliases: [String: String]) -> Confidence {
    let generic =
      ["NBA": "basketball", "NFL": "football", "MLB": "baseball", "NHL": "hockey"][league]
      ?? league.norm
    guard let board, guide.board == nil, guide.coverage == .full, coverage == .full,
      abs(start - guide.start) <= 1800, guide.division.isEmpty,
      ["", league.norm, generic].contains(guide.sport.norm),
      !guide.external.hasPrefix("espn:") || guide.external == external
    else { return .unverified }
    let labels =
      [
        "NFL": ["nfl", "nfl football", "national football league"],
        "NBA": ["nba", "nba basketball", "national basketball association"],
        "MLB": ["mlb", "mlb baseball", "major league baseball"],
        "NHL": ["nhl", "nhl hockey", "national hockey league"],
      ][league] ?? [league.norm]
    let explicitLeague = labels.contains(guide.league.norm) || labels.contains(guide.title.norm)
    var sides = guide.participants
    if sides.isEmpty && labels.contains(guide.title.norm) {
      for separator in [" at ", " vs. ", " vs ", " @ ", " v "] {
        let pair = guide.stage.lowercased().components(separatedBy: separator)
        if pair.count == 2 {
          sides = pair
          break
        }
      }
    } else if !guide.stage.isEmpty {
      return .unverified
    }
    guard board.recognizes(sides, aliases: aliases) else { return .unverified }
    if !explicitLeague {
      guard
        [
          "", "sports", "public sports", generic,
          "other sports",
        ].contains(guide.league.norm)
      else { return .unverified }
      return .probable
    }
    return abs(start - guide.start) <= 600 ? .verifiedMapping : .probable
  }
}

extension Catalog {
  func browse(with games: [Event], now: Double) -> [Event] {
    guard !games.isEmpty else { return events }
    let visible = games.filter { $0.end > now && !["final", "cancelled"].contains($0.status) }
    let remaining = events.filter { row in
      !games.contains { game in
        abs(row.start - game.start) <= 600 && now - game.updated < 600
          && game.scheduleMatch(row, aliases: aliases) >= .verifiedMapping
      }
    }
    return (visible + remaining).sorted { $0.start < $1.start }
  }

  func liveListings(_ rows: [Event], at now: Double, favorite: (Event) -> Bool) -> [Event] {
    var seen = Set<String>()
    return rows.filter { e in
      guard e.current(now) else { return false }
      return seen.insert(e.external.isEmpty ? e.id : e.external).inserted
    }.sorted { a, b in
      let aFavorite = favorite(a)
      let bFavorite = favorite(b)
      if aFavorite != bFavorite { return aFavorite }
      if a.board != nil && b.board != nil { return a.start > b.start }
      return a.board != nil && b.board == nil
    }
  }

  /// Network-only matches are manual channel shortcuts, never automatic game feeds.
  func networkShortcuts(for game: Event, now: Double, blocked: Set<String>) -> [Channel] {
    guard game.current(now), let board = game.board else { return [] }
    var labels = Set(board.networks.map(\.norm))
    if labels.contains("mnmt") { labels.insert("monumental sports network") }
    if labels.contains("nba tv") { labels.insert("nbatv") }
    let occupied = Set(events.lazy.filter { $0.current(now) }.map(\.channel))
    var matchups = [Channel]()
    var stations = [Channel]()
    var affiliates = [Channel]()
    for c in channels
    where !c.community && !["recording", "demo", "web", "addon", "tunarr"].contains(c.kind)
      && !occupied.contains(c.id) && !blocked.contains(game.id + "/" + c.id) && !RedZone.station(c)
    {
      let name = c.name.norm
      let words = name.split(separator: " ").map(String.init)
      if !Set(words).isDisjoint(with: [
        "preview", "recap", "replay", "highlights", "encore", "classic", "vsin", "radio", "shorts",
        "archive", "news",
      ]) {
        continue
      }
      let clean = words.filter {
        !["hd", "fhd", "4k", "sd", "1080p", "720p", "us", "usa", "geo", "blocked"].contains($0)
      }.joined(separator: " ")
      if labels.contains(clean) {
        stations.append(c)
        continue
      }
      if let first = words.first, ["fox", "abc", "nbc", "cbs"].contains(first),
        labels.contains(first), c.group == Discovery.Directory.us.label
      {
        affiliates.append(c)
        continue
      }
      // Event-named channels often omit XMLTV. Both opponents must be present, never
      // a single keyword, and the viewer must explicitly tune the channel.
      guard c.kind != "public", !words.contains(game.league == "NFL" ? "nba" : "nfl"),
        words.contains("vs") || words.contains("at") || c.name.contains("@")
          || c.name.contains(" - "),
        board.teamNames.count == 2
      else { continue }
      let padded = " " + name + " "
      if board.teamNames.allSatisfy({ variants in
        variants.contains { $0.count >= 3 && padded.contains(" " + $0 + " ") }
      }) {
        matchups.append(c)
      }
    }
    return matchups + stations + affiliates
  }
}

extension Channel {
  var community: Bool { kind == "community" || kind == "directory" }
  func communityTitle(_ hidden: Bool) -> String {
    if !hidden { return name }
    return group + " • " + String(id.prefix(5))
  }
}
extension Event {
  func mentionsBothSides(_ text: String) -> Bool {
    let choices = board?.teamNames ?? participants.map { [$0.norm] }
    let label = " " + text.norm + " "
    return choices.count == 2
      && choices.allSatisfy { side in
        side.contains { name in name.count >= 3 && label.contains(" " + name + " ") }
      }
  }
}
