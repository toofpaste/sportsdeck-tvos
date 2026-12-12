import XCTest

@testable import Deck

final class ProviderTests: XCTestCase {
  func testM3UGuide() throws {
    let m =
      "#EXTM3U\n#EXTINF:-1 tvg-id=\"abc\" group-title=\"MLB\" catchup-source=\"x\",TV\nhttps://a.test/a?session=1"
    let rows = try Playlist.parse(m, account: "a", base: nil)
    XCTAssertEqual(rows.first?.catchup, "x")
    XCTAssertEqual(rows.first?.id, try Playlist.parse(m + "2", account: "a", base: nil).first?.id)
    let xml =
      "<tv><programme start=\"19700101000000 -0800\" stop=\"19700101040000 -0800\" channel=\"abc\"><title>A at B</title></programme></tv>"
    let guide = XMLGuide(rows, now: 30000)
    XCTAssertEqual(try guide.read(Data(xml.utf8)).first?.start, 28800)
    XCTAssertThrowsError(try guide.read(Data(("<!DOCTYPE tv>" + xml).utf8)))
  }
  func testHLS() throws {
    let m = "#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXT-X-PLAYLIST-TYPE:EVENT\n#EXTINF:6,\na.ts"
    XCTAssertThrowsError(try HLS("<html>Gone</html>"))
    let a = try HLS(m)
    var tracker = Tracker()
    XCTAssertFalse(tracker.frozen(a, at: 0))
    XCTAssertTrue(tracker.frozen(a, at: 18))
    let b = try HLS(m + "\n#EXT-X-DISCONTINUITY\n#EXTINF:6,\nb.ts")
    XCTAssertFalse(tracker.frozen(b, at: 19))
    let end = try HLS(m + "\n#EXT-X-ENDLIST")
    XCTAssertFalse(tracker.frozen(end, at: 80))
    XCTAssertFalse(tracker.frozen(end, at: 200))
  }
}
