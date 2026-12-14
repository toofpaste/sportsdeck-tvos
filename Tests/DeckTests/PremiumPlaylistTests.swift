import Foundation
import XCTest

@testable import Deck

final class PremiumPlaylistTests: XCTestCase {
  let base = URL(string: "https://provider.example/playlist/lineup.m3u")!

  func testPersonalLinkIsHTTPSOnly() {
    XCTAssertEqual(PremiumPlaylist.address(" \n" + base.absoluteString + " "), base)
    for input in [
      "", "http://example.test", "file:///list", "https://a:b@example.test/",
      "https://example.test/x#a", "https://example.test/\nfoo", "//example.test/x",
    ] {
      XCTAssertNil(PremiumPlaylist.address(input))
    }
  }

  func testPlaylistIgnoresUnsafeRowsAndOrdersManualChoices() throws {
    let text = """
      #EXTM3U
      #EXTINF:-1 group-title="News",News
      https://media.example/news.m3u8
      #EXTINF:-1 group-title="StreamEast NBA",North Stars vs South Team
      /game1.m3u8
      #EXTINF:-1 group-title="StreamEast NBA",City Waves @ North Stars • Home
      /game2.m3u8
      #EXTINF:-1 group-title="StreamEast NBA",North Stars vs City Waves • Away
      /game3.m3u8
      #EXTINF:-1 group-title="StreamEast NBA",North Stars vs City Waves • Replay
      /game4.m3u8
      #EXTINF:-1 group-title="StreamEast NFL",NFL RedZone
      /zone.m3u8
      #EXTINF:-1,Unsafe
      http://other.example/test
      #EXTINF:-1,https://example.test/private
      /hidden.m3u8
      """
    let channels = try PremiumPlaylist.channels(Data(text.utf8), from: base)
    XCTAssertEqual(channels.count, 6)
    XCTAssertTrue(channels.allSatisfy { $0.account == PremiumPlaylist.account && $0.limit == 5 })
    let choices = PremiumPlaylist.choices(
      channels, teams: ["North Stars", "City Waves"], zone: false)
    XCTAssertEqual(
      choices.filter(\.suggested).map(\.channel.url),
      [
        "https://provider.example/game2.m3u8", "https://provider.example/game3.m3u8",
      ])
    XCTAssertEqual(choices.last?.channel.name, "News")
    let zone = PremiumPlaylist.choices(channels, teams: [], zone: true)
    XCTAssertEqual(zone.filter(\.suggested).map(\.channel.name), ["NFL RedZone"])
    XCTAssertFalse(
      PremiumPlaylist.choices(channels, teams: ["North Stars"], zone: false)
        .contains(where: \.suggested))
  }

  func testLoginScreensAndMediaSegmentsAreNotChannelLists() {
    for text in [
      "<html>login</html>", "#EXTM3U\n#EXTINF:4,A\nhttp://other.example/test",
      "#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,clip\n/segment.ts",
      "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\n/child.m3u8",
    ] {
      XCTAssertThrowsError(try PremiumPlaylist.channels(Data(text.utf8), from: base))
    }
  }
}
