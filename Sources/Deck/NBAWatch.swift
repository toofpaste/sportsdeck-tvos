import Foundation

/// The NBA publishes its own game cards on the daily schedule page. Read only league
/// metadata and the official Watch action. No player credentials or embed URLs are used.
enum NBAWatch {
  static func page(_ day: String) -> URL {
    let year = String(day.prefix(4))
    let month = String(day.dropFirst(4).prefix(2))
    let date = [year, month, String(day.suffix(2))].joined(separator: "-")
    return URL(string: "https://www.nba.com/games?date=" + date)!
  }

  static func games(_ data: Data, day: String, now: Double) throws -> [Event] {
    typealias Object = [String: Any]
    let text = String(decoding: data, as: UTF8.self)
    guard let start = text.range(of: "id=\"__NEXT_DATA__\""),
      let body = text[start.upperBound...].firstIndex(of: ">"),
      let end = text[body...].range(of: "</script>"),
      let root = try JSONSerialization.jsonObject(
        with: Data(text[text.index(after: body)..<end.lowerBound].utf8)) as? Object,
      let props = root["props"] as? Object, let page = props["pageProps"] as? Object,
      let date = page["selectedDate"] as? String,
      date.replacingOccurrences(of: "-", with: "") == day,
      let feed = page["gameCardFeed"] as? Object, let modules = feed["modules"] as? [Object]
    else { throw SourceError.invalid }
    var seen = Set<String>()
    var games = [Event]()
    let iso = ISO8601DateFormatter()
    for card in modules.flatMap({ $0["cards"] as? [Object] ?? [] }).prefix(60) {
      guard let game = card["cardData"] as? Object, game["leagueId"] as? String == "00",
        let id = game["gameId"] as? String, id.count == 10, id.allSatisfy(\.isNumber),
        let state = game["gameStatus"] as? Int, (1...3).contains(state),
        let stamp = game["gameTimeUtc"] as? String,
        let start = iso.date(from: stamp)?.timeIntervalSince1970,
        let away = game["awayTeam"] as? Object, let home = game["homeTeam"] as? Object,
        let a = away["teamName"] as? String, let b = home["teamName"] as? String, a != b,
        !a.isEmpty, !b.isEmpty, seen.insert(id).inserted
      else { continue }
      let aliases = [away, home].map { side in
        ["teamName", "teamTricode"].compactMap { (side[$0] as? String)?.norm }
      }
      let action = (game["actions"] as? [Object])?.first { $0["title"] as? String == "Watch" }
      let resource = action?["resourceLocator"] as? Object
      var watch: String?
      if resource?["resourceId"] as? String == id,
        let path = resource?["resourceUrl"] as? String,
        path.range(of: #"^/game/[a-z0-9-]+-[0-9]{10}\?watch$"#, options: .regularExpression) != nil,
        path.hasSuffix("-" + id + "?watch")
      {
        watch = "https://www.nba.com" + path
      }
      let stations = game["broadcasters"] as? Object ?? [:]
      let networks = ["nationalBroadcasters", "homeTvBroadcasters", "awayTvBroadcasters"]
        .flatMap { stations[$0] as? [Object] ?? [] }
        .compactMap { $0["broadcasterDisplayName"] as? String }.filter { !$0.isEmpty }
      let info = GameListing(day: day, networks: networks, teamNames: aliases, watch: watch)
      let status = state == 3 ? "final" : state == 2 ? "live" : "scheduled"
      let identity = "nba:game:" + id
      let finish = state == 3 ? now : max(start + 10800, state == 2 ? now + 900 : start)
      games.append(
        Event(
          id: identity, title: a + " at " + b, league: "NBA", start: start, end: finish,
          channel: "",
          participants: [a, b], external: identity, status: status, sport: "NBA", updated: now,
          board: info))
    }
    return games
  }

  static func combine(_ espn: [Event], _ official: [Event]) -> [Event] {
    var rows = espn
    for item in official {
      guard
        let index = rows.firstIndex(where: {
          $0.league == "NBA" && abs($0.start - item.start) <= 600
            && $0.board?.recognizes(item.participants, aliases: [:]) == true
        })
      else {
        if !rows.contains(where: { $0.board?.recognizes(item.participants, aliases: [:]) == true })
        {
          rows.append(item)
        }
        continue
      }
      guard var info = rows[index].board, let extra = item.board else { continue }
      info.watch = extra.watch
      for label in extra.networks where !info.networks.contains(label) {
        info.networks.append(label)
      }
      rows[index].board = info
    }
    return rows
  }
}
