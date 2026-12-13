import XCTest

@testable import Deck

final class ExpandedDiscoveryTests: XCTestCase {
  private let sunday = ISO8601DateFormatter().date(from: "2026-12-13T18:00:00Z")!
    .timeIntervalSince1970
  private func channel(_ name: String, _ guide: String = "") -> Channel {
    Channel(
      id: key(name), account: "test", name: name, guide: guide, group: "Sports",
      url: "https://example.org/test.m3u8")
  }
  func testCommunityCandidatesRequireSelection() {
    var link = channel("North Stars vs City Waves")
    link.kind = "community"
    link.group = "example.org"
    let event = Event.guide(
      title: "NBA: North Stars vs City Waves", category: "NBA", channel: link.id, start: sunday,
      end: sunday + 1000, now: sunday)
    XCTAssertTrue(event.mentionsBothSides(link.name))
    XCTAssertFalse(event.mentionsBothSides("North Stars vs East River"))
    XCTAssertFalse(link.communityTitle(true).contains("Stars"))
    XCTAssertTrue(
      Catalog(channels: [link], events: [event]).matches(
        event, now: sunday, blocked: [], approved: []
      ).isEmpty)
  }
  func testRedZoneSourcesStaySeparate() throws {
    let rz = channel("US | NFL Red Zone HD")
    let byID = channel("Channel 2", "NFLRedZone.us@SD")
    let overflow = channel("Overflow")
    let ordinary = channel("NFL Channel")
    let replay = channel("RedZone Highlights")
    var catalog = Catalog(channels: [rz, byID, overflow, ordinary, replay])
    XCTAssertEqual(
      catalog.redZoneFeeds(now: sunday, blocked: []).map(\.channel.id), [rz.id, byID.id])
    let show = Event.guide(
      title: "NFL RedZone", category: "Sports", channel: overflow.id, start: sunday,
      end: sunday + 9000, now: sunday)
    let game = Event.guide(
      title: "NFL: East vs West", category: "Sports", channel: ordinary.id, start: sunday,
      end: sunday + 9000, now: sunday)
    var conflict = game
    conflict.channel = byID.id
    conflict.id = "conflicting"
    catalog.events = [game, show, conflict]
    XCTAssertEqual(show.coverage, .whiparound)
    XCTAssertEqual(
      catalog.redZoneFeeds(now: sunday, blocked: []).map(\.channel.id), [overflow.id, rz.id])
    XCTAssertEqual(
      catalog.redZoneFeeds(now: sunday, blocked: [show.id + "/" + overflow.id]).count, 1)
    XCTAssertEqual(
      catalog.matches(game, now: sunday, blocked: [], approved: []).map(\.0.id), [ordinary.id])
    XCTAssertEqual(
      catalog.matches(show, now: sunday, blocked: [], approved: []).map(\.0.id), [overflow.id])
    XCTAssertFalse(RedZone.named("NFL Network"))
    XCTAssertFalse(RedZone.named("NFL RedZone Replay"))
  }

  func testSundayAndSimultaneousLeagues() throws {
    var nfl = Event(
      id: "nfl", title: "Away at Home", league: "NFL", start: sunday, end: sunday + 13000,
      channel: "",
      status: "scheduled", updated: sunday,
      board: GameListing(
        day: "20261213", networks: [], teamNames: [["away"], ["home"]], regularSeason: true))
    var nba = nfl
    nba.id = "nba"
    nba.league = "NBA"
    let games = Scoreboard.merge(
      [nba], replacing: "20261213", with: [nfl], now: sunday, league: .nfl)
    XCTAssertEqual(games.count, 2)
    XCTAssertEqual(RedZone.kickoff(games, now: sunday - 7200), sunday)
    XCTAssertNil(RedZone.kickoff([nba], now: sunday))
    nfl.board?.regularSeason = false
    XCTAssertNil(RedZone.kickoff([nfl], now: sunday))
    nfl.board?.regularSeason = true
    for shift in [8, 24, -24] {
      nfl.start = sunday + Double(shift) * 3600
      XCTAssertNil(RedZone.kickoff([nfl], now: nfl.start))
    }
    nfl.start = sunday
    nfl.status = "live"
    let pair = channel("NFL 02 | Away vs Home")
    let wrong = channel("NFL 01 | Away at Others")
    let recap = channel("Away at Home replay")
    let catalog = Catalog(channels: [pair, wrong, recap])
    XCTAssertEqual(catalog.networkShortcuts(for: nfl, now: sunday, blocked: []), [pair])
    XCTAssertTrue(catalog.matches(nfl, now: sunday, blocked: [], approved: []).isEmpty)
  }

  func testDirectorySelectionDedupAndSameOriginGuide() throws {
    let raw = """
      #EXTM3U x-tvg-url="https://other.example.org/out.xml, guide.xml.gz"
      #EXTINF:-1 tvg-id="Sports.uk",World Sport
      https://example.org/live.m3u8
      #EXTINF:-1 tvg-id="Films.uk",Film
      https://example.org/movies.m3u8
      #EXTINF:-1 tvg-id="ABC.us@KABC",ABC KABC
      https://example.org/local.m3u8
      #EXTINF:-1 tvg-id="Sports.uk",Sport
      https://example.org/video.mpd
      """
    let base = URL(string: "https://tv.example.org/user/list.m3u")!
    XCTAssertEqual(
      Playlist.declaredGuide(raw, base: base)?.absoluteString,
      "https://tv.example.org/user/guide.xml.gz")
    XCTAssertNil(
      Playlist.declaredGuide("#EXTM3U url-tvg=\"https://other.example.org/guide\"", base: base))
    let sports = try Discovery.channels(raw, directory: .free)
    let local = try Discovery.channels(raw, directory: .us)
    XCTAssertEqual(sports.map(\.name), ["World Sport"])
    XCTAssertEqual(local.map(\.name), ["ABC KABC"])
    XCTAssertEqual(
      Discovery.combine([.sports: sports, .us: local, .free: sports], region: "US").count, 2)
  }

  func testOfficialNBAWatchActionRequiresMatchingID() throws {
    let fixture = """
      <script id="__NEXT_DATA__" type="application/json">
        {"props":{"pageProps":{"selectedDate":"2026-12-12","gameCardFeed":{"modules":[{"cards":[{"cardData":{
        "gameId":"0000000012","leagueId":"00","gameStatus":2,"gameTimeUtc":"2026-12-13T00:00:00Z",
        "awayTeam":{"teamName":"East"},"homeTeam":{"teamName":"West"},
        "actions":[{"title":"Watch","resourceLocator":{"resourceId":"0000000012","resourceUrl":"/game/east-vs-west-0000000012?watch"}}]
        }}]}]}}}}
      </script>
      """
    func read(_ input: String) throws -> Event {
      try XCTUnwrap(NBAWatch.games(Data(input.utf8), day: "20261212", now: sunday).first)
    }
    let game = try read(fixture)
    XCTAssertEqual(game.board?.watch, "https://www.nba.com/game/east-vs-west-0000000012?watch")
    XCTAssertNil(
      try read(fixture.replacingOccurrences(of: "-0000000012?", with: "-0000000013?")).board?.watch)
    XCTAssertNil(
      try read(
        fixture.replacingOccurrences(of: "/game/east", with: "https://invalid.example/game/east")
      ).board?.watch)
    XCTAssertThrowsError(try NBAWatch.games(Data(fixture.utf8), day: "20261213", now: sunday))
    XCTAssertEqual(NBAWatch.combine([game], [game]).count, 1)
    XCTAssertEqual(
      NBAWatch.page("20261212").absoluteString, "https://www.nba.com/games?date=2026-12-12")
  }
  func testDownloadedDirectoriesAndSunday() throws {
    guard let dir = ProcessInfo.processInfo.environment["SPORTS_SAMPLES"] else { return }
    var parts = [Discovery.Directory: [Channel]]()
    for s in Discovery.Directory.allCases {
      let file = dir + "/feeds/" + s.rawValue
      parts[s] = try Discovery.channels(String(contentsOfFile: file, encoding: .utf8), directory: s)
    }
    let merged = Discovery.combine(parts, region: "US")
    XCTAssertEqual(merged.count, Set(merged.map(\.url)).count)
    print(
      "Directory counts by first appearance",
      Dictionary(grouping: merged, by: \.group).mapValues(\.count), "unique", merged.count)
    let now = Date().timeIntervalSince1970
    func load(_ file: String) throws -> Data {
      try Data(contentsOf: URL(fileURLWithPath: dir + "/nba/" + file))
    }
    let games = try Scoreboard.parse(load("nfl"), day: "20261213", now: now, league: .nfl)
    print(
      "Sunday games", games.count, "First Sunday afternoon kickoff",
      RedZone.kickoff(games, now: sunday) ?? 0)
    let primary = try Scoreboard.parse(load("espn"), day: "20261212", now: now)
    let official = try NBAWatch.games(load("nwatch"), day: "20261212", now: now)
    let nba = NBAWatch.combine(primary, official)
    print("Official games", official.count, "combined", nba.count)
    for row in nba where row.current(now) {
      print("Watch", row.title, row.board?.watch ?? "No official action")
    }
    let guide = try Discovery.programs(load("guide.gz"), for: merged, now: now)
    let catalog = Catalog(channels: merged, events: guide)
    let live = catalog.liveListings(catalog.browse(with: nba + games, now: now), at: now) { _ in
      false
    }
    print("Programs", guide.count, "on", Set(guide.map(\.channel)).count, "sources")
    for game in live where game.board != nil {
      print(
        game.title, "verified",
        catalog.matches(game, now: now, blocked: [], approved: []).filter {
          $0.1 >= .verifiedMapping
        }.count, "unverified", catalog.networkShortcuts(for: game, now: now, blocked: []).count)
    }
  }
}
