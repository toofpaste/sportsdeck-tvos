import XCTest

@testable import Deck

final class TVPlaybackTests: XCTestCase {
  func testOnlyAFormatErrorChangesThePlayerAndOnlyOnce() {
    var attempt = TVPlayback()
    for status in ["ready", "server", "loading", "unconfirmed", "unavailable", "ended"] {
      XCTAssertFalse(attempt.observe(status))
    }
    XCTAssertEqual(attempt.mode, .mobile)
    XCTAssertTrue(attempt.observe("format"))
    XCTAssertEqual(attempt.mode, .system)
    XCTAssertFalse(attempt.observe("format"))
    XCTAssertTrue(attempt.retried)
  }

  func testNeverReplacePlayingVideoOrManualChoice() {
    var attempt = TVPlayback()
    XCTAssertFalse(attempt.observe("playing"))
    XCTAssertFalse(attempt.observe("format"))
    XCTAssertTrue(attempt.started)
    attempt.switchMode()
    XCTAssertFalse(attempt.started)
    XCTAssertFalse(attempt.observe("format"))
    XCTAssertEqual(attempt.mode, .system)
  }

  func testFeatureReportReflectsTheRealEngine() {
    XCTAssertEqual(TVPlayback.report("1100"), "Mobile • HLS")
    XCTAssertEqual(
      TVPlayback.report("0111"), "Apple TV • HLS + Media Source + Managed Media Source")
    XCTAssertEqual(TVPlayback.report("1000"), "Mobile • No supported web video format")
    XCTAssertEqual(TVPlayback.report("unknown"), "Video capabilities unavailable")
    XCTAssertEqual(TVPlayback.report("0X01"), "Video capabilities unavailable")
  }
}
