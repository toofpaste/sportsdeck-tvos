import Foundation
import XCTest

@testable import Deck

final class EmbedSETests: XCTestCase {
  let now = 1_797_129_200.0
  var row: [String: Any] {
    [
      "id": "test_A", "title": "North Stars - City Waves", "away": "North Stars",
      "home": "City Waves",
      "category_slug": "nba", "sport": "basketball", "league": "NBA", "start": now - 200,
      "end": now + 3600,
      "status": "live", "streams_count": 2, "online_streams": 1,
      "embed_url": "https://embedse.com/m/test_A",
    ]
  }
  func listing(_ rows: [Any], age: Double = 0) throws -> [WebMatch] {
    try EmbedSE.parse(
      JSONSerialization.data(withJSONObject: ["ok": true, "matches": rows, "updated_at": now - age]
      ), now: now)
  }
  func testTeamJoinKeepsBoardAndDoesNotCreateAVPlayerCandidates() throws {
    let item = try XCTUnwrap(try listing([row]).first)
    var game = item.event
    game.board = GameListing(
      day: "fixture", networks: ["Example"], teamNames: [["city waves"], ["north stars"]])
    game.id = "espn:nba:test"
    game.external = game.id
    game.participants.reverse()
    let joined = WebSchedule([item], alongside: [game], now: now)
    XCTAssertTrue(joined.additions.isEmpty)
    XCTAssertEqual(joined.byEvent[game.id]?.id, item.id)
    XCTAssertEqual(
      joined.byEvent[game.id]?.page()?.absoluteString,
      "https://toofpaste.github.io/sportsdeck-tvos/#test_A")
    XCTAssertTrue(Catalog().matches(game, now: now, blocked: [], approved: []).isEmpty)
    var other = game
    other.start += 3 * 3600
    XCTAssertFalse(item.sameFixture(other))
    other = game
    other.league = "WNBA"
    XCTAssertFalse(item.sameFixture(other))
    other = game
    other.board = GameListing(
      day: "fixture", networks: [], teamNames: [["north stars"], ["south river"]])
    XCTAssertFalse(item.sameFixture(other))
  }
  func testRedZoneIsSeparateFromGames() throws {
    var zone = row
    zone["category_slug"] = "nfl"
    zone["title"] = "NFL Red Zone HD"
    zone["away"] = NSNull()
    zone["home"] = NSNull()
    let matches = try listing([zone])
    let schedule = WebSchedule(matches, now: now)
    XCTAssertTrue(schedule.additions.isEmpty)
    XCTAssertTrue(schedule.byEvent.isEmpty)
    XCTAssertEqual(schedule.redZone?.event.coverage, .whiparound)
    zone["title"] = "NFL RedZone Highlights"
    XCTAssertTrue(try listing([zone]).isEmpty)
  }
  func testFutureAndStaleMatchesAreUnavailable() throws {
    var future = row
    future["status"] = "upcoming"
    let match = try XCTUnwrap(try listing([future]).first)
    XCTAssertFalse(match.available(now))
    XCTAssertThrowsError(try listing([row], age: 301))
    let live = try XCTUnwrap(try listing([row]).first)
    XCTAssertFalse(live.available(now + 300))
    future["status"] = "ended"
    XCTAssertTrue(try listing([future]).isEmpty)
    future = row
    future["streams_count"] = 0
    future["online_streams"] = 0
    future["embed_url"] = NSNull()
    XCTAssertFalse(try XCTUnwrap(try listing([future]).first).available(now))
  }
  func testMalformedAndCrossMatchLinks() throws {
    var bad = row
    bad["id"] = "../game"
    var wrong = row
    wrong["embed_url"] = "https://embedse.com/m/not_the_game"
    XCTAssertEqual(try listing([bad, NSNull(), wrong, row, row]).count, 1)
    XCTAssertNil(EmbedSE.player("test%2F3"))
    XCTAssertNil(EmbedSE.player("x", server: 0))
    XCTAssertEqual(EmbedSE.retryDelay("104", now: now), 104)
    XCTAssertEqual(EmbedSE.retryDelay("1", now: now), 60)
  }
  func testServerPickerIsBoundToCurrentGame() throws {
    let event = try XCTUnwrap(try listing([row]).first)
    var detail = row
    let server: [String: Any] = [
      "id": "a", "server": 1, "name": "Waves", "language": NSNull(),
      "status": "online", "embed_url": "https://embedse.com/m/test_A/1",
    ]
    var bad = server
    bad["embed_url"] = "https://embedse.com/m/unrelated/1"
    detail["streams"] = [bad, server, server]
    func read() throws -> WebMatch? {
      try EmbedSE.parse(
        JSONSerialization.data(withJSONObject: ["ok": true, "updated_at": now, "match": detail]),
        now: now, detail: event
      ).first
    }
    let match = try XCTUnwrap(try read())
    XCTAssertEqual(match.servers.map(\.name), ["Waves"])
    XCTAssertEqual(match.page(match.servers[0])?.fragment, "test_A/1")
    detail["home"] = "Other team"
    XCTAssertThrowsError(try read())
    detail["id"] = "other"
    XCTAssertThrowsError(try read())
  }
  func testBaseballAndHockeyRemainDistinct() throws {
    for league in ["mlb", "nhl", "nfl"] {
      var game = row
      game["category_slug"] = league
      game["league"] = league.uppercased()
      let event = try XCTUnwrap(try listing([game]).first?.event)
      XCTAssertEqual(event.section, league.uppercased())
      XCTAssertEqual(event.participants, ["North Stars", "City Waves"])
      XCTAssertFalse(event.viewingPage?.contains("nba.com") == true)
    }
  }
  func testPlaylistCheckAndPlayerErrors() {
    let master = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=9000\nlow/index.m3u8"
    let base = URL(string: "https://example.org/game/main.m3u8")!
    XCTAssertEqual(NativeCheck.variant(master, at: base)?.path, "/game/low/index.m3u8")
    XCTAssertNil(
      NativeCheck.variant(
        master.replacingOccurrences(of: "low/", with: "https://localhost/"), at: base))
    let media = "#EXTM3U\n#EXT-X-TARGETDURATION:8\n#EXTINF:8,\n1.ts"
    XCTAssertTrue(NativeCheck.media(media))
    for bad in [master, media + "\n#EXT-X-ENDLIST", "<html>no video</html>"] {
      XCTAssertFalse(NativeCheck.media(bad))
    }
    XCTAssertTrue(NativeCheck.failureMessage(status: 403, code: nil).contains("403"))
    XCTAssertTrue(NativeCheck.failureMessage(status: 0, code: -11828).contains("format"))
  }
}
