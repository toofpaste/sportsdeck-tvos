import XCTest

final class RemoteTests: XCTestCase {
  func testHomeAndRemote() {
    let app = XCUIApplication()
    app.launchArguments = ["--demo"]
    app.launch()
    XCTAssertTrue(app.staticTexts["Live Now"].firstMatch.waitForExistence(timeout: 20))
    let remote = XCUIRemote.shared
    let watch = app.buttons["primary-watch"]
    XCTAssertTrue(watch.waitForExistence(timeout: 6))
    XCTAssertTrue(watch.label.contains("Watch best feed"))
    if !watch.hasFocus { remote.press(.down) }
    if !watch.hasFocus { remote.press(.left) }
    if !watch.hasFocus && app.tabBars.buttons["Home"].hasFocus { remote.press(.down) }
    XCTAssertTrue(watch.hasFocus, app.debugDescription)
    let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    capture.name = "SportsDeck-Home"
    capture.lifetime = .keepAlways
    add(capture)
    remote.press(.right)
    XCTAssertTrue(app.buttons["Details & feeds"].hasFocus)
    remote.press(.right)
    XCTAssertTrue(app.buttons["Multiview"].firstMatch.hasFocus)
    remote.press(.left)
    remote.press(.left)
    XCTAssertTrue(watch.hasFocus)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Add game"].waitForExistence(timeout: 12))
    remote.press(.menu)
    XCTAssertTrue(watch.waitForExistence(timeout: 8))
    remote.press(.down)
    remote.press(.right)
    XCTAssertTrue(app.buttons.count > 0)
  }

  func testUnmatchedNBAOnHome() {
    let app = XCUIApplication()
    app.launchArguments = ["--demo", "--empty-nba-guide"]
    app.launch()
    XCTAssertTrue(
      app.staticTexts["North Stars at City Waves"].firstMatch.waitForExistence(timeout: 20))
    let action = app.buttons["primary-watch"]
    XCTAssertTrue(action.waitForExistence(timeout: 6))
    XCTAssertTrue(action.label.contains("Where to watch"))
    let remote = XCUIRemote.shared
    if !action.hasFocus { remote.press(.down) }
    XCTAssertTrue(action.hasFocus)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Connect provider"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts["No playable source available"].firstMatch.exists)
    XCTAssertTrue(app.buttons["Official NBA viewing options"].exists)
    XCTAssertTrue(app.buttons["Community links"].exists)
    XCTAssertFalse(app.buttons["Watch Best Source"].exists)
    let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    capture.name = "Schedule-without-feed"
    capture.lifetime = .keepAlways
    add(capture)
    remote.press(.menu)
    XCTAssertTrue(action.waitForExistence(timeout: 5))
  }
}
