import Foundation

/// A burst of independent failures is an outage signal, not individual source evidence.
struct OutageWindow {
  private var recent = [String: Double]()
  private(set) var suspendedUntil = 0.0
  mutating func sample(domain: String, stalled: Bool, now: Double) {
    recent = recent.filter { now - $0.value < 4 }
    if stalled {
      recent[domain] = now
      if recent.count >= 2 && now >= suspendedUntil {
        suspendedUntil = now + 12
        recent.removeAll()
      }
    } else {
      recent[domain] = nil
    }
  }
  func suspended(at now: Double) -> Bool { now < suspendedUntil }
}
