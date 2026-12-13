import Foundation

// Public website navigation only. WebKit owns device approval and all session data.
enum StreamEast {
  static let account = URL(string: "https://auth.streamea.st/my-account/")!
  static let device = URL(string: "https://auth.streamea.st/tv")!
  static let activate = URL(string: "https://auth.streamea.st/activate")!
  static let mirrors = [
    "streameast.ph", "streameast.ga", "streameast.cf", "streameast.ch",
    "streameast.ec", "streameast.fi", "streameast.is", "streameast.ml",
    "streameast.ms", "streameast.ps", "streameast.sg", "streameast.sk",
    "thestreameast.fun", "thestreameast.ru", "thestreameast.su",
  ]
  static let hosts = Set(mirrors.flatMap { [$0, "v2." + $0] })
  static let preferred = "v2.streameast.ph"
  static func home(_ host: String) -> URL {
    URL(string: "https://" + (hosts.contains(host) ? host : preferred) + "/")!
  }

  static func code(_ display: String?) -> String? {
    guard let display, display.utf8.count <= 10 else { return nil }
    let raw = display.replacingOccurrences(of: " ", with: "")
    guard raw.utf8.count == 6,
      raw.utf8.allSatisfy({
        (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0)
      })
    else { return nil }
    return raw
  }

  struct Page: Decodable {
    let state: String
    var reason: String?
    var signedIn: Bool?
    var code: String?
    var countdown: String?
    var rows: [Listing]?
    var muted: Bool?
    var playing: Bool?
  }

  // Only paths published by the current website are used. Never construct a stream URL.
  struct Listing: Identifiable, Decodable, Equatable {
    let name: String
    let path: String
    var teams: [String]?
    var start: Double?
    var id: String { path }
    var league: String { String(path.split(separator: "/").first ?? "").uppercased() }

    func valid(for game: Listing? = nil) -> Bool {
      guard !name.clean.isEmpty, name.count <= 160, path.utf8.count <= 300,
        !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
      else { return false }
      if let game {
        guard game.valid(), path.hasPrefix(game.path) else { return false }
        let suffix = String(path.dropFirst(game.path.count))
        return suffix.range(of: #"^[1-9][0-9]{0,2}/?$"#, options: .regularExpression) != nil
          && !suffix.contains(where: \.isNewline)
      }
      return path.range(of: #"^/[a-z0-9-]+/[a-z0-9_-]+/$"#, options: .regularExpression) != nil
        && path.last == "/"
    }
    func matches(_ game: Event, at now: Double) -> Bool {
      guard valid(), game.current(now), game.league.uppercased() == league else { return false }
      if game.coverage == .whiparound { return league == "NFL" && RedZone.named(name) }
      guard game.coverage == .full, game.stage.isEmpty, game.division.isEmpty,
        let start, abs(start - game.start) <= 900, let teams, teams.count == 2,
        Set(teams.map(\.norm)).count == 2, game.participants.count == 2
      else { return false }
      return Set(teams.map(\.norm)) == Set(game.participants.map(\.norm))
        || game.board?.recognizes(teams, aliases: [:]) == true
    }
  }
  static func listings(_ rows: [Listing]?, for game: Listing? = nil) -> [Listing] {
    var seen = Set<String>()
    return (rows ?? []).prefix(500).filter { $0.valid(for: game) && seen.insert($0.id).inserted }
  }
  static func singleMatch(_ games: [Listing], event: Event?, zone: Bool, now: Double) -> Listing? {
    let matches = games.filter { row in
      if zone { return row.valid() && row.league == "NFL" && RedZone.named(row.name) }
      return event.map { row.matches($0, at: now) } ?? false
    }
    return matches.count == 1 ? matches.first : nil
  }
}
