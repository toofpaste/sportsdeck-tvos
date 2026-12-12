import XCTest

@testable import Deck

final class DiscoveryTests: XCTestCase {
  func testAutoDiscovery() throws {
    let input = """
      #EXTM3U
      #EXTINF:-1 tvg-id="Test.fr@SD",Sports France
      https://example.org/media.m3u8
      #EXTINF:-1 tvg-id="North.us@HD",North Field (1080p)
      https://stream.example.org/north.m3u8
      #EXTINF:-1 tvg-id="Home.us",Bad
      https://127.0.0.1/bad
      """
    let channels = try Discovery.channels(input)
    XCTAssertEqual(channels.map(\.name), ["North Field", "Sports France"])
    let xml =
      "<tv><programme channel=\"North.us@HD\" start=\"19700101000000 +0000\" stop=\"19700101010000 +0000\"><title>Golf Invitational</title></programme></tv>"
    let programs = try Discovery.programs(Data(xml.utf8), for: channels, now: 100)
    XCTAssertEqual(programs.count, 1)
    XCTAssertEqual(programs[0].section, "Golf")
    let result = Catalog(channels: channels, events: programs).matches(
      programs[0], now: 100, blocked: [], approved: [])
    XCTAssertEqual(result.map { $0.0.name }, ["North Field"])
  }
  func testDownloadedCatalog() throws {
    guard let root = ProcessInfo.processInfo.environment["DECK_SAMPLES"] else { return }
    let rows = try Discovery.channels(String(contentsOfFile: root + "/sports.m3u", encoding: .utf8))
    let events = try Discovery.programs(
      Data(contentsOf: URL(fileURLWithPath: root + "/guide.gz")), for: rows,
      now: Date().timeIntervalSince1970)
    print(
      "Discovered \(rows.count) HTTPS sources, \(events.count) guide entries across \(Set(events.map(\.channel)).count) sources"
    )
    XCTAssertFalse(rows.isEmpty)
    XCTAssertFalse(events.isEmpty)
  }
}
