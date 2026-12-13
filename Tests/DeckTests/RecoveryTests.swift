import XCTest

@testable import Deck

final class RecoveryTests: XCTestCase {
  var r = Recovery(), t = 0.0
  override func setUp() {
    r.begin("first", 0)
    run(.progress, 3)
  }
  @discardableResult func run(_ s: Signal, _ n: Int = 1) -> Action {
    var result = Action.stay
    for _ in 0..<n {
      t += 1
      result = r.step(s, at: t)
    }
    return result
  }
  func testSingleAndDouble() {
    for d in [1, 3, 4, 7] {
      for _ in 0..<2 {
        run(.waiting, d)
        run(.progress, 3)
        XCTAssertNil(r.deadline)
        XCTAssertEqual(r.phase, .playing)
      }
      run(.progress, 121)
    }
  }
  func testRepeated() {
    for _ in 0..<2 {
      run(.waiting, 4)
      run(.progress, 2)
    }
    run(.waiting, 3)
    XCTAssertNil(r.deadline)
    XCTAssertEqual(run(.waiting), .reload)
    XCTAssertEqual(r.stats(at: t).count, 3)
    XCTAssertEqual(r.stats(at: t).seconds, 12)
    let end = r.deadline
    r.sameSource(t)
    XCTAssertEqual(r.stats(at: t).count, 3)
    XCTAssertEqual(run(.waiting, 20), .alternate)
    XCTAssertEqual(r.deadline, end)
    let version = r.generation
    run(.progress, 2)
    XCTAssertFalse(r.validSwitch(t, generation: version))
    run(.progress, 121)
    XCTAssertEqual(r.stats(at: t).count, 0)
  }
  func testWindowAndGaps() {
    run(.waiting, 4)
    run(.progress, 60)
    run(.waiting, 4)
    run(.progress, 60)
    run(.waiting, 4)
    XCTAssertNil(r.deadline)
    XCTAssertEqual(r.stats(at: t).count, 2)
    run(.progress)
    run(.waiting, 2)
    XCTAssertEqual(r.stats(at: t).count, 2)
    run(.progress, 51)
    XCTAssertEqual(r.stats(at: t).seconds, 8)
  }
  func testSustained() {
    run(.waiting, 11)
    XCTAssertNil(r.deadline)
    XCTAssertEqual(run(.waiting), .reload)
    XCTAssertEqual(r.stats(at: t).count, 1)
    r.sameSource(t)
    run(.waiting, 19)
    XCTAssertEqual(run(.waiting), .alternate)
    r.begin("two", t, switching: true)
    run(.waiting, 20)
    r.sameSource(t)
    XCTAssertEqual(run(.waiting, 20), .exhausted)
  }
  func testIntentAndTiming() {
    for signal in [Signal.pause, .seek, .offline, .suspend, .pressure, .unknown] {
      run(signal, 200)
      XCTAssertNil(r.deadline)
      run(.progress, 3)
    }
    XCTAssertEqual(r.stats(at: t).count, 0)
    r.target = 10
    run(.waiting, 19)
    XCTAssertNil(r.deadline)
    XCTAssertEqual(run(.waiting), .reload)
  }
  func testHardAndLock() {
    XCTAssertEqual(run(.missingSegment), .reload)
    XCTAssertNil(r.deadline)
    XCTAssertEqual(run(.auth), .refresh)
    let end = r.deadline
    r.sameSource(t)
    XCTAssertEqual(run(.auth), .alternate)
    XCTAssertEqual(r.deadline, end)
    r.begin("two", t, switching: true)
    XCTAssertEqual(run(.hard), .alternate)
    r.begin("three", t, switching: true)
    XCTAssertEqual(run(.hard), .exhausted)
    r.begin("one", t)
    r.locked = true
    XCTAssertEqual(run(.hard), .exhausted)
  }
  func testManagedAndStabilization() {
    r.managed = true
    run(.waiting, 12)
    XCTAssertEqual(r.phase, .recovering)
    run(.waiting, 5)
    XCTAssertEqual(run(.waiting), .alternate)
    r.begin("two", t, switching: true)
    run(.progress, 2)
    run(.waiting, 17)
    XCTAssertNil(r.deadline)
    run(.waiting)
    XCTAssertNotNil(r.deadline)
  }
  func testLimits() {
    var c = Capacity()
    XCTAssertTrue(c.reserve("one", account: "a", limit: 1, now: t))
    XCTAssertFalse(c.reserve("record", account: "a", limit: 1, now: t))
    c.release("one")
    for account in ["a", "b", "c", "d"] {
      XCTAssertEqual(
        c.reserve(account, account: account, limit: 2, now: t, probe: true),
        ["a", "b"].contains(account))
    }
    XCTAssertFalse(c.reserve("second", account: "a", limit: 3, now: t, probe: true))
    XCTAssertTrue(c.reserve("second", account: "a", limit: 1, now: t + 31, probe: true))
    var circuit = Circuit()
    for n in 1...3 { circuit.fail(Double(n)) }
    XCTAssertTrue(circuit.open)
    XCTAssertEqual(circuit.ready, 243)
  }
  func testMatching() {
    let a = Event.guide(
      title: "MLB: A vs B • Game 1", category: "Sports", channel: "a", start: 0, end: 9000, now: 5)
    var b = a
    b.channel = "b"
    b.id = "b"
    b.participants.reverse()
    XCTAssertEqual(a.confidence(in: b, now: 100), .verifiedMapping)
    for change in [
      { (x: inout Event) in x.league = "NFL" }, { $0.stage = "Game 2" }, { $0.start = 4000 },
      { $0.status = "postponed" }, { $0.participants = ["A", "C"] }, { $0.coverage = .replay },
      { $0.coverage = .highlights },
    ] {
      var other = b
      change(&other)
      XCTAssertEqual(a.confidence(in: other, now: 100), .unverified)
    }
    for pair in [("NCAA Basketball • Men", "NCAA Basketball • Women"), ("NHL", "NBA")] {
      var x = a
      var y = b
      x.league = pair.0
      y.league = pair.1
      XCTAssertEqual(x.confidence(in: y, now: 5), .unverified)
    }
    for (league, left, right) in [
      ("Golf", "Main", "Featured"), ("Motorsports", "Race", "Qualifying"),
    ] {
      var x = a
      var y = b
      x.league = league
      y.league = league
      x.stage = left
      y.stage = right
      XCTAssertEqual(x.confidence(in: y, now: 5), .unverified)
    }
    let catalog = Catalog(
      channels: [Channel(id: "b", account: "1", name: "TV", guide: "", group: "", url: "")],
      events: [b])
    XCTAssertEqual(catalog.matches(a, now: 100, blocked: [], approved: []).count, 1)
    XCTAssertTrue(catalog.matches(a, now: 100, blocked: [a.id + "/b"], approved: []).isEmpty)
  }
}

final class BudgetTests: XCTestCase {
  func testCrossProviderOutage() {
    var detector = OutageWindow()
    detector.sample(domain: "one", stalled: true, now: 10)
    detector.sample(domain: "one", stalled: true, now: 11)
    XCTAssertFalse(detector.suspended(at: 11))
    detector.sample(domain: "two", stalled: true, now: 12)
    XCTAssertTrue(detector.suspended(at: 20))
    XCTAssertFalse(detector.suspended(at: 26))
  }
  func testStartupGraceAndMissingSegment() {
    var r = Recovery()
    r.begin("a", 0)
    XCTAssertEqual(r.step(.waiting, at: 19), .stay)
    XCTAssertEqual(r.step(.waiting, at: 20), .reload)
    r.sameSource(20)
    XCTAssertEqual(r.step(.auth, at: 38), .refresh)
    r.sameSource(38)
    XCTAssertEqual(r.deadline, 80)
    XCTAssertEqual(r.step(.hard, at: 39), .alternate)
    let old = r.generation
    r.begin("b", 40, switching: true)
    XCTAssertFalse(r.validSwitch(41, generation: old))
    XCTAssertEqual(r.step(.waiting, at: 80), .exhausted)
  }
  func testSwitchBudgetWithoutProgress() {
    var r = Recovery()
    r.begin("alpha", 0)
    XCTAssertEqual(r.step(.hard, at: 1), .alternate)
    r.begin("beta", 2, switching: true)
    XCTAssertEqual(r.step(.hard, at: 3), .alternate)
    r.begin("gamma", 4, switching: true)
    XCTAssertEqual(r.step(.hard, at: 5), .exhausted)
    XCTAssertEqual(r.step(.waiting, at: 34), .stay)
    XCTAssertEqual(r.step(.waiting, at: 35), .reload)
  }
  func testHealthAndSpoilers() {
    let good = Health(played: 500, starts: 3, observed: 100)
    let bad = Health(played: 500, stalled: 90, starts: 3, failures: 3, observed: 100, headroom: 10)
    XCTAssertGreaterThan(good.score(100, preferred: false), bad.score(100, preferred: true))
    let unknown = Health(headroom: Double.nan)
    XCTAssertTrue(unknown.score(120, preferred: false).isFinite)
    let game = Event.guide(
      title: "MLB: A beats B 8-1", category: "Baseball", channel: "n", start: 0, end: 100, now: 2)
    XCTAssertFalse(game.label(true).contains("8-1"))
    XCTAssertTrue(game.label(false).contains("8-1"))
  }
}
