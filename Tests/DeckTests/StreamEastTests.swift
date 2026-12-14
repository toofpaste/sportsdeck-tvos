import Foundation
import XCTest

@testable import Deck

final class StreamEastTests: XCTestCase {
  typealias Row = StreamEast.Listing
  let row = Row(
    name: "Stars vs Waves", path: "/nba/stars-vs-waves-1/", teams: ["Stars", "Waves"], start: 1010)
  let event = Event(
    id: "a", title: "Waves at Stars", league: "NBA", start: 1000, end: 5000, channel: "",
    participants: ["Waves", "Stars"])

  func testOnlyExactMirrorHosts() {
    XCTAssertEqual(StreamEast.hosts.count, 30)
    for base in StreamEast.mirrors {
      for host in [base, "v2." + base] {
        XCTAssertEqual(StreamEast.home(host).absoluteString, "https://" + host + "/")
      }
    }
    for host in [
      "v2.streameast.cf.bad.example", "notstreameast.ga", "streameast.ga@bad.example",
      "v3.streameast.ga", "streameast.ga:8888", "auth.streamea.st",
    ] {
      XCTAssertEqual(StreamEast.home(host).host, StreamEast.preferred)
    }
  }
  func testPublicIndexRejectsUnrelatedRedirects() {
    let host = StreamEast.preferred
    for address in [
      "https://v2.streameast.ph/", "https://v2.streameast.ph/connect.php",
      "https://auth.streamea.st/SsoHandoff.php",
    ] {
      XCTAssertTrue(StreamEast.indexRedirect(URL(string: address)!, host: host))
    }
    for address in [
      "https://example.com/", "https://v2.streameast.ga/",
      "https://auth.streamea.st/my-account/", "http://v2.streameast.ph/",
      "https://v2.streameast.ph:8443/", "https://who@v2.streameast.ph/",
      "https://v2.streameast.ph/nba/stars/",
    ] {
      XCTAssertFalse(StreamEast.indexRedirect(URL(string: address)!, host: host))
    }
  }

  func testPublicIndexOnlyUsesValidLiveListings() {
    let title = #"<span class="m-card__title">NFL RedZone</span>"#
    let zone =
      #"<a class="m-card m-card--live m-card--event" href="/nfl/nfl-redzone-2/">"# + title + "</a>"
    let team = """
      <div class="m-card m-card--live" data-time="1010" data-team-names="Stars|Waves">
        <a class="m-card__link" href="/nba/stars-vs-waves-1/"></a>
      </div>
      """
    let other = zone.replacingOccurrences(of: "/nfl/nfl-redzone-2/", with: "/nfl/different/")
    let index = #"<div id="se-live-matches">"# + team + team + zone
    let invalid =
      other.replacingOccurrences(of: "m-card--live", with: "m-card--upcoming")
      + other.replacingOccurrences(of: "/nfl/", with: "//outside.test/")
      + other.replacingOccurrences(of: "different/", with: "different/?query=1")
      + other.replacingOccurrences(of: title, with: "") + zone
    let rows = StreamEast.publicGames(index + invalid)
    XCTAssertEqual(rows, [row, Row(name: "NFL RedZone", path: "/nfl/nfl-redzone-2/")])
    XCTAssertTrue(StreamEast.publicGames(team).isEmpty)
    XCTAssertTrue(StreamEast.publicGames(index + String(repeating: "a", count: 1_000_000)).isEmpty)
  }

  func testDeviceCode() {
    XCTAssertEqual(StreamEast.code("8B4 C2X"), "8B4C2X")
    for display in ["--- ---", "AB@ CD1", "abcdé", "1234567", "123456\n", "３４５６７８", ""] {
      XCTAssertNil(StreamEast.code(display))
    }
  }
  func testNoCrossGameOrExternalServer() {
    XCTAssertTrue(Row(name: "Waves", path: row.path + "4").valid(for: row))
    for path in [
      "//bad.example/x/", "/nba/../", "/nba/other/1", "/nba/%2e%2e/", row.path + "0",
      row.path + "2?token=x", row.path + "3\n", row.path + "-8",
    ] {
      let item = Row(name: "x", path: path)
      XCTAssertFalse(item.valid(for: row))
      XCTAssertFalse(item.valid())
    }
    XCTAssertEqual(StreamEast.listings([row, row]), [row])
  }
  func testRequiresUniqueLiveFixture() {
    XCTAssertEqual(StreamEast.singleMatch([row], event: event, zone: false, now: 1100), row)
    XCTAssertNil(StreamEast.singleMatch([row, row], event: event, zone: false, now: 1100))
    XCTAssertFalse(row.matches(event, at: 5010))
    var other = event
    other.participants = ["Waves", "Suns"]
    XCTAssertFalse(row.matches(other, at: 1100))
    other = event
    other.league = "NHL"
    XCTAssertFalse(row.matches(other, at: 1100))
    other = event
    other.start = 3000
    XCTAssertFalse(row.matches(other, at: 3100))
    let zone = Row(name: "NFL RedZone", path: "/nfl/nfl-redzone-1/")
    XCTAssertEqual(StreamEast.singleMatch([row, zone], event: nil, zone: true, now: 1100), zone)
    XCTAssertFalse(zone.matches(event, at: 1100))
  }
}
