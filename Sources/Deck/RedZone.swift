import Foundation

/// RedZone is a separate channel, never a candidate for any one game.
enum RedZone {
  static func named(_ label: String) -> Bool {
    let tokens = label.norm.replacingOccurrences(of: "red zone", with: "redzone")
      .split(separator: " ").filter {
        !["hd", "sd", "uhd", "us", "usa", "4k", "1080p", "720p", "fhd", "live"].contains($0)
      }
    return [
      "nfl redzone", "redzone", "nflredzone", "nfl sunday ticket redzone", "nflsundayticketredzone",
    ].contains(tokens.joined(separator: " "))
  }
  static func station(_ c: Channel) -> Bool {
    guard !c.community && !["demo", "recording", "web", "addon", "tunarr"].contains(c.kind) else {
      return false
    }
    let id = c.guide.lowercased().split(separator: "@").first.map(String.init) ?? ""
    return ["nflredzone.us", "nflsundayticketredzone.us"].contains(id) || named(c.name)
  }
  static func program(_ e: Event) -> Bool {
    guard [.full, .whiparound].contains(e.coverage), !e.channel.isEmpty,
      !["replay", "recap", "highlights", "encore", "preview", "rewind"].contains(
        where: e.stage.norm.contains)
    else { return false }
    return named(e.title)
      && (e.title.norm.contains("nfl") || e.league.norm.contains("nfl")
        || e.coverage == .whiparound)
  }
  // This is when the first Sunday afternoon game starts, not an invented EPG slot.
  static func kickoff(_ games: [Event], now: Double) -> Double? {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    return games.compactMap { event -> Double? in
      guard event.league == "NFL", event.board?.regularSeason == true,
        !["cancelled", "postponed"].contains(event.status),
        event.start > now - 7 * 3600, event.start < now + 86400
      else { return nil }
      let date = Date(timeIntervalSince1970: event.start)
      guard cal.component(.weekday, from: date) == 1,
        (12...17).contains(cal.component(.hour, from: date))
      else { return nil }
      return event.start
    }.min()
  }
}

extension Catalog {
  func redZoneFeeds(now: Double, blocked: Set<String>) -> [(channel: Channel, program: Event?)] {
    let active = Dictionary(grouping: events.filter { $0.current(now) }, by: \.channel)
    var feeds = [(channel: Channel, program: Event?)]()
    for c in channels where !["recording", "web", "addon", "tunarr", "demo"].contains(c.kind) {
      if let current = active[c.id] {
        guard let show = current.first(where: RedZone.program), now - show.updated <= 21600,
          !blocked.contains(show.id + "/" + c.id)
        else { continue }
        feeds.append((c, show))
      } else if RedZone.station(c) && !blocked.contains("channel/" + c.id + "/" + c.id) {
        feeds.append((c, nil))
      }
    }
    return feeds.sorted { $0.program != nil && $1.program == nil }
  }
}
