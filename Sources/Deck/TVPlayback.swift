// Each attempt is scoped to the game and server selected in MatchPlayer.
// Switching web presentation must never pick a different broadcast.
struct TVPlayback: Equatable {
  enum Mode: String {
    case mobile = "Mobile"
    case system = "Apple TV"
    var alternate: Self { self == .mobile ? .system : .mobile }
  }

  private(set) var mode = Mode.mobile
  private(set) var started = false
  private(set) var retried = false

  mutating func observe(_ state: String) -> Bool {
    if state == "playing" { started = true }
    guard state == "format", !started, !retried else { return false }
    mode = mode.alternate
    retried = true
    return true
  }

  // A manual choice pins the mode for that attempt. Retry keeps the selected server.
  mutating func switchMode() {
    mode = mode.alternate
    started = false
    retried = true
  }

  static func report(_ bits: String) -> String {
    guard bits.count == 4, bits.allSatisfy({ $0 == "0" || $0 == "1" }) else {
      return "Video capabilities unavailable"
    }
    let features = zip(bits.dropFirst(), ["HLS", "Media Source", "Managed Media Source"])
      .compactMap { $0.0 == "1" ? $0.1 : nil }
    let profile = bits.first == "1" ? "Mobile" : "Apple TV"
    return profile + " • "
      + (features.isEmpty ? "No supported web video format" : features.joined(separator: " + "))
  }
}
