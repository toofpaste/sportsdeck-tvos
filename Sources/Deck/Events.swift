import Foundation

let sports = [
  "NFL", "MLB", "NCAA Football", "NCAA Basketball • Men", "NCAA Basketball • Women", "NBA", "WNBA",
  "NHL", "Golf", "Soccer", "Tennis", "Motorsports", "Combat Sports", "Rugby", "Cricket",
  "Winter / Action", "Other Sports",
]
enum Coverage: String, Codable, CaseIterable {
  case full, alternate, featured, whiparound, commentary, highlights, replay, personal, demo
}
enum Confidence: Int, Comparable {
  case unverified, probable, verifiedMapping, explicit
  static func < (l: Self, r: Self) -> Bool { l.rawValue < r.rawValue }
}
func key(_ value: String) -> String {
  String(
    value.utf8.reduce(UInt64(14_695_981_039_346_656_037)) {
      ($0 ^ UInt64($1)) &* 1_099_511_628_211
    }, radix: 16)
}
extension String {
  var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
  var norm: String {
    folding(
      options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")
    ).lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
  }
}
struct Channel: Codable, Identifiable, Hashable {
  var id: String, account: String, name: String, guide: String, group: String, url: String
  var kind = "direct", limit = 1, domain = "", language = "", country = "", catchup = "", logo = ""
  var origin: String { domain.isEmpty ? URL(string: url)?.host ?? account : domain }
  var managed: Bool { kind == "dispatcharr" }
}
struct Event: Codable, Identifiable, Hashable {
  var id: String, title: String, league: String, start: Double, end: Double, channel: String
  var coverage: Coverage = .full
  var participants: [String] = [], stage = "", division = "", external = "", status = "",
    sport = "", updated: Double = 0
  var board: GameListing? = nil
  func current(_ now: Double) -> Bool {
    if id.hasPrefix("embedse:") {
      return status == "live" && now - updated < 300 && updated <= now + 120 && end > now
    }
    if board != nil {
      return status == "live" && now - updated < 600 && updated <= now + 300 && end > now
    }
    return start <= now && end > now
      && !["postponed", "cancelled", "final"].contains(status.lowercased())
  }
  var section: String {
    sports.first { $0.norm == league.norm } ?? sports.first { $0.norm == sport.norm }
      ?? "Other Sports"
  }
  func label(_ hidden: Bool) -> String {
    if !hidden || coverage == .demo { return title }
    if coverage == .whiparound && RedZone.program(self) { return "NFL RedZone" }
    if coverage == .full
      && title.range(
        of:
          #"(?i)\b(win[s]?|beats?|upsets?|defeats?|final|champions?|victory|loss|results?|highlights?|recap|eliminated|advances?)\b|\d\s*[-–:]\s*\d"#,
        options: .regularExpression) == nil
    {
      return title
    }
    return participants.count == 2
      && participants.allSatisfy({ $0.rangeOfCharacter(from: .decimalDigits) == nil })
      ? participants.joined(separator: " vs ") : "\(league) • \(coverage.rawValue.capitalized)"
  }
  func confidence(in other: Event, now: Double, aliases: [String: String] = [:]) -> Confidence {
    guard coverage == other.coverage, other.end > now, end > now,
      ![status.lowercased(), other.status.lowercased()].contains(where: {
        ["cancelled", "postponed", "final"].contains($0)
      }),
      other.updated == 0 || (now - other.updated <= 21600 && other.updated <= now + 300),
      abs(start - other.start) <= 1800
    else { return .unverified }
    if board != nil {
      guard current(now) else { return .unverified }
      return scheduleMatch(other, aliases: aliases)
    }
    guard stage.norm == other.stage.norm,
      division.norm == other.division.norm,
      sport.isEmpty || other.sport.isEmpty || sport.norm == other.sport.norm
    else { return .unverified }
    if !external.isEmpty && !other.external.isEmpty
      && external.split(separator: ":").first == other.external.split(separator: ":").first
      && external != other.external
    {
      return .unverified
    }
    if id == other.id && channel == other.channel { return .explicit }
    let both = !external.isEmpty && external == other.external
    if both && external.hasPrefix("xmltv:") && title == other.title && start == other.start {
      return .explicit
    }
    guard league.norm == other.league.norm else { return .unverified }
    func names(_ e: Event) -> [String] {
      e.participants.map { aliases[$0.norm]?.norm ?? $0.norm }.sorted()
    }
    if participants.count == 2 && other.participants.count == 2 {
      guard names(self) == names(other), Set(names(self)).count == 2 else { return .unverified }
      if both { return .explicit }
      guard
        !["", "sports", "other sports", "basketball", "ncaa", "college basketball", "football"]
          .contains(league.norm),
        !names(self).contains(""), abs(start - other.start) <= 600
      else { return .probable }
      return .verifiedMapping
    }
    if both { return .explicit }
    return title.norm == other.title.norm ? .probable : .unverified
  }
  static func guide(
    title: String, category: String, channel: String, start: Double, end: Double, now: Double,
    detail: String = ""
  ) -> Self {
    let pair = title.components(separatedBy: ": ")
    let league = pair.count > 1 ? pair[0].clean : category
    let game = pair.dropFirst(pair.count > 1 ? 1 : 0).joined(separator: ": ")
    let parts = game.components(separatedBy: " • ")
    var teams: [String] = []
    for delim in [" vs. ", " vs ", " at ", " @ ", " v "] {
      let split = parts[0].components(separatedBy: delim).map(\.clean)
      if split.count == 2 {
        teams = split
        break
      }
    }
    let words = (title + " " + category + " " + detail).norm
    let markers: [(String, Coverage)] = [
      ("highlight", .highlights), ("replay", .replay), ("encore", .replay), ("featured", .featured),
      ("whip", .whiparound), ("redzone", .whiparound), ("red zone", .whiparound),
      ("commentary", .commentary),
      ("alternate", .alternate),
    ]
    let coverage = markers.first { words.contains($0.0) }?.1 ?? .full
    let stage = ([detail] + Array(parts.dropFirst())).filter { !$0.isEmpty }.joined(separator: " ")
    return Self(
      id: key("\(channel)|\(start)|\(title)|\(stage)"), title: game, league: league, start: start,
      end: end, channel: channel, coverage: coverage, participants: teams, stage: stage,
      updated: now)
  }
}
struct Catalog: Codable {
  var channels: [Channel] = []
  var events: [Event] = []
  var aliases: [String: String] = [:]
  func matches(_ event: Event, now: Double, blocked: Set<String>, approved: Set<String>) -> [(
    Channel, Confidence
  )] {
    let byID = Dictionary(channels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var found: [String: (Channel, Confidence)] = [:]
    for other in events where other.current(now) && other.coverage == event.coverage {
      guard let source = byID[other.channel], !source.community,
        !blocked.contains(event.id + "/" + source.id)
      else {
        continue
      }
      let rank = event.confidence(in: other, now: now, aliases: aliases)
      if rank >= .probable {
        if event.coverage == .full && (RedZone.station(source) || RedZone.program(other)) {
          continue
        }
        if RedZone.program(event) && !RedZone.program(other) { continue }

        let actual: Confidence = approved.contains(event.id + "/" + other.id) ? .explicit : rank
        if actual > (found[source.id]?.1 ?? .unverified) { found[source.id] = (source, actual) }
      }
    }
    return found.values.sorted { $0.0.id < $1.0.id }
  }
}
struct Health: Codable {
  var played = 0.0, stalled = 0.0, starts = 0.0, failures = 0.0, observed = 0.0
  var headroom: Double?, startup: Double?, freshness: Double?
  mutating func decay(_ now: Double) {
    let f = exp(-max(0, now - observed) / 86400)
    played *= f
    stalled *= f
    starts *= f
    failures *= f
    observed = now
  }
  func score(_ now: Double, preferred: Bool) -> Double {
    var h = self
    h.decay(now)
    let stability = (30 + h.played) / (60 + h.played + 8 * h.stalled + 60 * h.failures)
    let success = (1 + h.starts) / (2 + h.starts + h.failures)
    func metric(_ x: Double?) -> Double {
      guard let x, x.isFinite, x >= 0 else { return 0.5 }
      return 0.5 + (min(x, 1) - 0.5) * exp(-max(0, now - observed) / 3600)
    }
    return 0.4 * stability + 0.2 * success + 0.15 * metric(headroom.map { $0 / 2 }) + 0.1
      * metric(startup.map { 1 / (1 + $0 / 5) }) + 0.1 * metric(freshness) + (preferred ? 0.05 : 0)
  }
}
struct Circuit {
  var failures: [Double] = [], ready = 0.0, attempts = 0
  mutating func fail(_ now: Double) {
    failures = failures.filter { now - $0 <= 120 } + [now]
    attempts += 1
    ready = now + min(900, 60 * pow(2, Double(attempts - 1)))
  }
  var open: Bool { failures.count >= 3 }
}
