import Foundation

struct Patience: Codable, Equatable {
  var version = 1
  var minimum = 2.0, confirmed = 2.0, sustained = 12.0, window = 120.0, total = 12.0, incidents = 3
  var startup = 20.0, budget = 60.0, stabilization = 20.0, candidates = 3
  func threshold(target: Double?, lowLatency: Bool) -> Double {
    let duration = target.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0
    return min(30, max(sustained, lowLatency ? 0 : 2 * duration))
  }
}
enum Phase: String {
  case idle, resolving, preparing, playing, degraded, recovering, switching, userPaused, seeking,
    suspended, networkOffline, ended, exhausted
}
enum Signal {
  case progress, waiting, missingSegment, hard, auth, capacity, unknown, pause, seek, suspend,
    offline, pressure, ended
}
enum Action: Equatable { case stay, reduce, reload, refresh, alternate, exhausted }
struct Incident {
  var spans: [ClosedRange<Double>] = []
  var counted = false
  mutating func add(_ start: Double, _ end: Double) {
    if let old = spans.last, old.upperBound == start {
      spans[spans.count - 1] = old.lowerBound...end
    } else {
      spans.append(start...end)
    }
  }
  func duration(since cutoff: Double) -> Double {
    spans.reduce(0) { $0 + max(0, $1.upperBound - max(cutoff, $1.lowerBound)) }
  }
}
/// Samples describe the elapsed interval, in monotonic seconds. One owner per tile.
struct Recovery {
  var policy = Patience()
  var target: Double?, ll = false, managed = false, locked = false
  private(set) var phase: Phase = .idle, reason = "", deadline: Double?, tried = Set<String>()
  private var currentID = ""
  private var history: [Incident] = [], active = false, good = 0.0, last = 0.0, started = false
  private var initial = 0.0, stableUntil = 0.0, next = 0.0, attempt = 0, refreshed = false,
    reloaded = false, segment = false
  private var armed = true, waitingServer = false, hard = false
  var generation = 0
  mutating func begin(_ id: String, _ now: Double, switching: Bool = false) {
    if !switching {
      deadline = nil
      tried = []
      attempt = 0
      stableUntil = 0
    } else {
      stableUntil = now + policy.stabilization
    }
    currentID = id
    generation += 1
    phase = .preparing
    tried.insert(id)
    last = now
    initial = now
    history = []
    started = false
    active = false
    good = 0
    armed = true
    refreshed = false
    segment = false
    reloaded = false
    waitingServer = false
    hard = false
  }
  mutating func sameSource(_ now: Double) {
    generation += 1
    initial = now
    last = now
    started = false
    phase = .preparing
    good = 0
  }
  func stats(at now: Double) -> (count: Int, seconds: Double) {
    let d = history.filter(\.counted).map { $0.duration(since: now - policy.window) }.filter {
      $0 > 0
    }
    return (d.count, d.reduce(0, +))
  }
  var continuous: Double {
    active && good == 0 ? (history.last?.spans.last.map { $0.upperBound - $0.lowerBound } ?? 0) : 0
  }
  func validSwitch(_ now: Double, generation: Int) -> Bool {
    self.generation == generation && phase == .switching && now < (deadline ?? 0)
      && (hard || good < policy.confirmed)
  }
  mutating func exhaust(_ now: Double) -> Action {
    phase = .exhausted
    generation += 1
    next = now + min(300, 30 * pow(2, Double(attempt)))
    attempt += 1
    deadline = nil
    return .exhausted
  }
  mutating func step(_ s: Signal, at now: Double) -> Action {
    guard now >= last else { return .stay }
    let dt = now - last
    last = now
    if phase == .idle || phase == .ended { return .stay }
    if s == .ended {
      phase = .ended
      deadline = nil
      return .stay
    }
    if [.pause, .seek, .suspend, .offline, .pressure].contains(s) {
      phase =
        s == .pause
        ? .userPaused : s == .seek ? .seeking : s == .offline ? .networkOffline : .suspended
      good = 0
      active = false
      deadline = nil
      waitingServer = false
      initial = now
      generation += 1
      return s == .pressure ? .reduce : .stay
    }
    if phase == .exhausted {
      guard now >= next else { return .stay }
      deadline = now + policy.budget
      reloaded = true
      tried = [currentID]
      hard = false
      return .reload
    }
    if let deadline, now >= deadline { return exhaust(now) }
    history.removeAll { ($0.spans.last?.upperBound ?? 0) <= now - policy.window }
    if history.isEmpty { active = false }
    if s == .progress {
      good += dt
      started = true
      if good >= policy.confirmed {
        if phase == .switching { generation += 1 }
        active = false
        armed = true
        deadline = nil
        reloaded = false
        refreshed = false
        segment = false
        waitingServer = false
        attempt = 0
        hard = false
        phase = .playing
        tried = [currentID]
      } else if deadline == nil {
        phase = .playing
      }
      return .stay
    }
    if phase == .switching {
      good = 0
      return .stay
    }
    if waitingServer {
      good = 0
      if now < next { return .stay }
      waitingServer = false
    } else if s == .hard || s == .capacity || s == .auth {
      hard = true
      reason = s == .auth ? "Authorization" : s == .capacity ? "Capacity" : "Playback error"
    } else if s == .missingSegment && !segment {
      segment = true
      reason = "Refresh playlist"
      return .reload
    } else if !started {
      let grace = min(45, max(policy.startup, (target ?? 0) * 3))
      guard now - initial >= grace else { return .stay }
      reason = "Startup timeout"
    } else {
      guard s == .waiting || s == .missingSegment else {
        good = 0
        active = false
        return .stay
      }
      if !active {
        history.append(Incident())
        active = true
      }
      good = 0
      history[history.count - 1].add(now - dt, now)
      if history.last!.duration(since: now - policy.window) >= policy.minimum {
        history[history.count - 1].counted = true
      }
      let tally = stats(at: now)
      let repeated =
        tally.count >= policy.incidents && tally.seconds >= policy.total && history.last!.counted
        && armed
      let sustained = continuous >= policy.threshold(target: target, lowLatency: ll)
      phase = .degraded
      guard now >= stableUntil && (sustained || repeated) else {
        return continuous == policy.minimum ? .reduce : .stay
      }
      armed = false
      reason = sustained ? "Sustained buffering" : "Repeated buffering"
    }
    phase = .recovering
    if deadline == nil { deadline = now + policy.budget }
    if s == .auth && !refreshed {
      refreshed = true
      return .refresh
    }
    if managed && !hard && !reloaded {
      waitingServer = true
      next = now + 6
      reloaded = true
      return .stay
    }
    if !hard && !reloaded {
      reloaded = true
      return .reload
    }
    guard !locked && tried.count < policy.candidates else { return exhaust(now) }
    phase = .switching
    return .alternate
  }
}
struct Capacity {
  struct Slot { var owner: String, probe: Bool, until: Double }
  var slots: [String: Slot] = [:]
  mutating func reserve(_ id: String, account: String, limit: Int, now: Double, probe: Bool = false)
    -> Bool
  {
    slots = slots.filter { $0.value.until > now }
    let others = slots.filter { $0.key != id }.values
    let mine = others.filter { $0.owner == account }
    guard mine.count < limit,
      !probe || (others.filter(\.probe).count < 2 && !mine.contains(where: \.probe))
    else { return false }
    slots[id] = Slot(owner: account, probe: probe, until: now + 30)
    return true
  }
  mutating func release(_ id: String) { slots[id] = nil }
}
