import XCTest

@testable import Deck

final class NBAScheduleTests: XCTestCase {
  let time = ISO8601DateFormatter().date(from: "2026-12-13T00:23:00Z")!.timeIntervalSince1970
  func game(_ name: String = "STATUS_IN_PROGRESS", state: String = "in") throws -> Event {
    let payload = """
      {"leagues":[{"slug":"nba"}],"events":[
        {"id":"123","date":"2026-12-13T00:00Z","status":{"type":{"name":"\(name)","state":"\(state)"}},
        "competitions":[{"broadcasts":[{"names":["MNMT","MNMT"]}],"competitors":[
          {"homeAway":"home","score":"13","team":{"displayName":"Washington Wizards","name":"Wizards","abbreviation":"WSH","location":"Washington"}},
          {"homeAway":"away","score":"17","team":{"displayName":"Charlotte Hornets","name":"Hornets","abbreviation":"CHA","location":"Charlotte"}}]}]},
        {"id":"124","date":"malformed"}
      ]}
      """
    return try XCTUnwrap(Scoreboard.parse(Data(payload.utf8), day: "20261212", now: time).first)
  }
  func testLiveWithoutAnyChannels() throws {
    let e = try game()
    let empty = Catalog()
    let all = empty.browse(with: [e], now: time)
    XCTAssertEqual(empty.liveListings(all, at: time) { _ in false }.map(\.id), ["espn:nba:123"])
    XCTAssertEqual(e.section, "NBA")
    XCTAssertEqual(e.title, "Charlotte Hornets at Washington Wizards")
    XCTAssertEqual(e.networkLabel, "Monumental Sports Network (MNMT)")
    XCTAssertEqual(e.start, time - 23 * 60)
    XCTAssertTrue(empty.matches(e, now: time, blocked: [], approved: []).isEmpty)
    XCTAssertFalse(String(decoding: try JSONEncoder().encode(e), as: UTF8.self).contains("score"))
    XCTAssertEqual(try JSONDecoder().decode(Event.self, from: JSONEncoder().encode(e)), e)
  }
  func testEasternDaysAndLateFinish() throws {
    XCTAssertEqual(Scoreboard.days(at: time), ["20261212", "20261213"])
    XCTAssertEqual(Scoreboard.days(at: time + 5 * 3600), ["20261213", "20261212", "20261214"])
    let e = try game()
    XCTAssertFalse(e.current(time + 601))
    for (name, state) in [
      ("STATUS_SCHEDULED", "pre"), ("STATUS_DELAYED", "in"), ("STATUS_POSTPONED", "pre"),
      ("STATUS_FINAL", "post"), ("STATUS_CANCELED", "post"),
    ] {
      let next = try game(name, state: state)
      XCTAssertFalse(next.current(time))
      let all = Scoreboard.merge([e], replacing: "20261212", with: [next], now: time)
      XCTAssertEqual(all, [next])
      if next.status == "final" { XCTAssertTrue(Catalog().browse(with: all, now: time).isEmpty) }
    }
    XCTAssertTrue(try game("STATUS_HALFTIME").current(time))
    let other = Data(#"{"leagues":[{"slug":"wnba"}],"events":[]}"#.utf8)
    XCTAssertThrowsError(try Scoreboard.parse(other, day: "20261212", now: time))
  }
  func testEvidenceAndNetworkOnlyShortcut() throws {
    let e = try game()
    let channel = Channel(
      id: "a", account: "a", name: "Monumental Sports Network", guide: "a", group: "Sports",
      url: "https://example.org/a.m3u8")
    var catalog = Catalog(channels: [channel])
    XCTAssertEqual(catalog.networkShortcuts(for: e, now: time, blocked: []), [channel])
    XCTAssertTrue(catalog.matches(e, now: time, blocked: [], approved: []).isEmpty)
    func listing(_ title: String, _ detail: String = "") -> Event {
      Event.guide(
        title: title, category: "Sports", channel: "a", start: e.start, end: e.end, now: time,
        detail: detail)
    }
    for bad in [
      listing("NBA Basketball"), listing("NBA: Hornets at Celtics"),
      listing("WNBA: Hornets at Wizards"), listing("NBA: Hornets at Wizards • Highlights"),
      listing("NBA: Hornets at Wizards • Replay"), listing("NBA: Hornets at Wizards • Game 2"),
    ] {
      catalog.events = [bad]
      XCTAssertTrue(catalog.matches(e, now: time, blocked: [], approved: []).isEmpty)
      XCTAssertTrue(catalog.networkShortcuts(for: e, now: time, blocked: []).isEmpty)
    }
    let guide = listing("NBA Basketball", "Charlotte Hornets at Washington Wizards")
    catalog.events = [guide]
    XCTAssertEqual(catalog.browse(with: [e], now: time), [e])
    XCTAssertEqual(
      catalog.matches(e, now: time, blocked: [], approved: []).first?.1, .verifiedMapping)
    XCTAssertTrue(catalog.matches(e, now: time, blocked: [e.id + "/a"], approved: []).isEmpty)
    XCTAssertEqual(e.confidence(in: listing("NBA: WSH vs CHA"), now: time), .verifiedMapping)
    XCTAssertEqual(e.confidence(in: listing("Wizards vs Hornets"), now: time), .probable)
    var wrongTime = guide
    wrongTime.start += 2400
    XCTAssertEqual(e.confidence(in: wrongTime, now: time), .unverified)
    let xml = """
      <tv><programme channel="a" start="20261213000000 +0000" stop="20261213030000 +0000"><title>NBA Basketball</title><sub-title>Hornets at Wizards</sub-title><previously-shown/></programme></tv>
      """
    let replay = try XCTUnwrap(XMLGuide([channel], now: time).read(Data(xml.utf8)).first)
    XCTAssertEqual(e.confidence(in: replay, now: time), .unverified)
  }
  func testDownloadedScoreboard() throws {
    guard let root = ProcessInfo.processInfo.environment["NBA_SAMPLES"] else { return }
    let now = Date().timeIntervalSince1970
    let teams = try Scoreboard.parse(
      Data(contentsOf: URL(fileURLWithPath: root + "/espn")), day: Scoreboard.days(at: now)[0],
      now: now)
    let channels = try Discovery.channels(
      String(contentsOfFile: root + "/sports.m3u", encoding: .utf8))
    let guide = try Discovery.programs(
      Data(contentsOf: URL(fileURLWithPath: root + "/guide.gz")), for: channels, now: now)
    let catalog = Catalog(channels: channels, events: guide)
    let visible = catalog.browse(with: teams, now: now)
    let live = catalog.liveListings(visible, at: now) { _ in false }
    print("NBA scoreboard: \(teams.count) games, \(teams.filter{$0.current(now)}.count) live")
    for row in teams where row.current(now) {
      XCTAssertTrue(live.contains { $0.id == row.id })
      print(
        "Live Now: \(row.title), networks: \(row.networkLabel), guide candidates: \(catalog.matches(row,now:now,blocked:[],approved:[]).count)"
      )
    }
  }
}
