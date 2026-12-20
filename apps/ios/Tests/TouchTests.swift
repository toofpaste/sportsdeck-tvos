import XCTest

final class TouchTests: XCTestCase {
  let app = XCUIApplication()

  override func setUp() {
    super.setUp()
    continueAfterFailure = false
  }

  func launch(_ extra: [String] = []) {
    app.launchArguments = ["--demo"] + extra
    app.launch()
    XCUIDevice.shared.orientation = .landscapeLeft
    XCTAssertTrue(app.buttons["primary-watch"].waitForExistence(timeout: 20))
    XCTAssertGreaterThan(app.windows.firstMatch.frame.width, app.windows.firstMatch.frame.height)
  }

  func tap(_ id: String) {
    let button = app.buttons[id].firstMatch
    XCTAssertTrue(button.waitForExistence(timeout: 8), "Missing \(id)")
    button.tap()
  }

  func capture(_ name: String) {
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }

  func testLandscapeMultiview() {
    launch()
    XCTAssertTrue(app.buttons["primary-watch"].label.contains("Watch best feed"))
    capture("iPhone-Home")
    tap("primary-watch")
    XCTAssertTrue(app.buttons["Add game"].waitForExistence(timeout: 10))
    let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-demo'"))
      .firstMatch.identifier
    let others = (1...4).filter { first != "tile-demo\($0)" }
    for n in others {
      tap("Add game")
      tap("Guide")
      tap("Demo \(n)")
      XCTAssertTrue(app.buttons["tile-demo\(n)"].waitForExistence(timeout: 8))
    }
    XCTAssertFalse(app.buttons["Add game"].exists)
    let last = app.buttons["tile-demo\(others.last!)"]
    last.tap()
    let playing = NSPredicate(
      format: "value CONTAINS[c] 'Sound on' AND value CONTAINS[c] 'playing'")
    expectation(for: playing, evaluatedWith: last)
    waitForExpectations(timeout: 15)
    XCTAssertEqual(
      app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-demo'")).count, 4)
    XCTAssertEqual(app.buttons.matching(identifier: "Mute").count, 1)
    capture("iPhone-Multiview")
    tap("Save layout")
    tap("Stop Playback")
    tap("Library")
    tap("Restore multiview")
    XCTAssertTrue(app.buttons["tile-demo4"].waitForExistence(timeout: 8))
    tap("Stop Playback")
  }

  func testFullscreenBackgroundAndReturn() {
    launch()
    tap("primary-watch")
    let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-demo'"))
      .firstMatch
    XCTAssertTrue(tile.waitForExistence(timeout: 10))
    let playing = NSPredicate(format: "value CONTAINS[c] 'playing'")
    expectation(for: playing, evaluatedWith: tile)
    waitForExpectations(timeout: 20)
    tap("Hide controls")
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(
      app.wait(for: .runningBackground, timeout: 8) || app.state == .runningBackgroundSuspended)
    // Allow the system window to finish its transition before capturing it.
    Thread.sleep(forTimeInterval: 2)
    capture("iPhone-Background")
    app.activate()
    XCTAssertTrue(tile.waitForExistence(timeout: 10))
    tile.tap()
    let controls = app.buttons["Hide controls"]
    XCTAssertTrue(controls.waitForExistence(timeout: 8))
    let result = controls.value as? String ?? "Missing PiP result"
    print("Native fullscreen handoff • " + result)
    XCTAssertTrue(["PiP started", "PiP unsupported"].contains(result), result)
    tap("Pause")
    XCUIDevice.shared.press(.home)
    app.activate()
    XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 8))
    tap("Stop Playback")
  }

  func testLeagueGuideAndSettings() {
    launch()
    tap("Sports")
    tap("redzone")
    XCTAssertTrue(app.staticTexts["No RedZone feed connected"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["Community links"].exists)
    capture("iPhone-RedZone")
    tap("Done")
    tap("Guide")
    XCTAssertTrue(app.buttons["Demo 1"].waitForExistence(timeout: 6))
    capture("iPhone-Guide")
    tap("Search")
    XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5))
    tap("Settings")
    XCTAssertTrue(app.switches["Synthetic demo"].waitForExistence(timeout: 6))
    tap("Home")
    tap("Details & feeds")
    XCTAssertTrue(app.buttons["Watch Best Source"].waitForExistence(timeout: 8))
    tap("Watch Best Source")
    tap("Pause")
    tap("Play")
    tap("Browse")
    tap("Return to player")
    tap("Stop Playback")
  }

  func testUnmatchedNBA() {
    launch(["--empty-nba-guide"])
    XCTAssertTrue(app.buttons["primary-watch"].label.contains("Where to watch"))
    tap("primary-watch")
    XCTAssertTrue(app.staticTexts["No playable source available"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["Community links"].exists)
    XCTAssertFalse(app.buttons["Watch Best Source"].exists)
    capture("iPhone-NBA")
    tap("Community links")
    XCTAssertTrue(app.staticTexts["No matching community links"].waitForExistence(timeout: 6))
    tap("Done")
    XCTAssertTrue(app.buttons["primary-watch"].waitForExistence(timeout: 6))
  }
}

extension TouchTests {
  func testStreamEastTeams() {
    app.launchArguments = ["--demo", "--embed-fixture"]
    app.launch()
    XCUIDevice.shared.orientation = .landscapeLeft
    XCTAssertTrue(app.buttons["web-watch"].waitForExistence(timeout: 20))
    tap("web-watch")
    tap("Servers")
    XCTAssertTrue(app.buttons["Automatic server selection"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["Stars • EN • Online"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["Waves • EN • Online"].exists)
    capture("iPhone-TeamFeeds")
    tap("Waves • EN • Online")
    XCTAssertTrue(app.staticTexts["Waves • EN • Online"].waitForExistence(timeout: 6))
    tap("Back")
    XCTAssertTrue(app.buttons["web-watch"].waitForExistence(timeout: 8))
  }
}

extension TouchTests {
  func testPremiumSystemFullscreen() {
    launch(["--premium-linked", "--premium-video"])
    tap("Settings")
    tap("premium-open")
    tap("premium-game")
    tap("premium-feed")
    XCTAssertTrue(
      app.staticTexts["Press Play to start"].waitForExistence(timeout: 12), app.debugDescription)
    tap("Play or pause")
    // A fullscreen control surface is only shown once the player reports
    // a running video with a nonzero width.
    let feeds = app.buttons["Feeds"]
    if !feeds.waitForNonExistence(timeout: 15) {
      capture("iPhone-SystemStart")
      XCTAssertTrue(app.staticTexts["Playing"].exists, app.debugDescription)
      tap("Fullscreen")
    }
    Thread.sleep(forTimeInterval: 2)
    capture("iPhone-SystemVideo")
    let button = app.buttons["Picture in Picture"]
    let returned = NSPredicate(format: "exists == true AND value == 'System fullscreen'")
    let transition = XCTNSPredicateExpectation(predicate: returned, object: button)
    let outcome = XCTWaiter.wait(for: [transition], timeout: 25)
    capture("iPhone-SystemReturn")
    XCTAssertEqual(outcome, .completed, app.debugDescription)
    XCTAssertTrue(app.staticTexts["Stars HD"].exists, app.debugDescription)
    tap("Feeds")
    XCTAssertTrue(app.buttons["premium-feed"].waitForExistence(timeout: 8))
  }

  func testPremiumApprovalAndFeeds() {
    app.launchArguments = ["--demo", "--embed-fixture", "--premium-transition"]
    app.launch()
    XCUIDevice.shared.orientation = .landscapeLeft
    XCTAssertTrue(app.buttons["web-watch"].waitForExistence(timeout: 20))
    tap("Settings")
    tap("premium-open")
    XCTAssertTrue(
      app.staticTexts["premium-code"].waitForExistence(timeout: 15), app.debugDescription)
    XCTAssertTrue(app.buttons["New code"].exists)
    capture("iPhone-Premium")
    XCTAssertTrue(app.buttons["premium-watch"].waitForExistence(timeout: 32), app.debugDescription)
    XCTAssertFalse(app.staticTexts["premium-code"].exists)
    XCTAssertFalse(app.buttons["premium-game"].firstMatch.exists)
    XCTAssertTrue(app.buttons["Home"].isSelected, app.debugDescription)
    XCTAssertTrue(app.buttons["web-watch"].exists)
    capture("iPhone-PremiumHome")
    tap("premium-watch")
    XCTAssertTrue(app.buttons["Feeds"].waitForExistence(timeout: 25), app.debugDescription)
    XCTAssertTrue(app.staticTexts["Stars HD"].exists, app.debugDescription)
    XCTAssertTrue(
      app.staticTexts["Press Play to start"].waitForExistence(timeout: 10), app.debugDescription)
    tap("Picture in Picture")
    XCTAssertTrue(
      app.staticTexts["Play the video before starting Picture in Picture."].waitForExistence(
        timeout: 6))
    tap("OK")
    tap("Fullscreen")
    XCTAssertTrue(app.buttons["Show controls"].waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(app.buttons["Feeds"].exists)
    capture("iPhone-PremiumFullscreen")
    // The fixture has a poster but no playing media. Leaving the app must
    // reach WebKit's handoff path without starting the paused video.
    XCUIDevice.shared.press(.home)
    app.activate()
    let paused = NSPredicate(format: "value == 'Paused on handoff'")
    expectation(for: paused, evaluatedWith: app.buttons["Show controls"])
    waitForExpectations(timeout: 12)
    tap("Show controls")
    tap("Fill")
    XCTAssertTrue(app.buttons["Show controls"].waitForExistence(timeout: 5), app.debugDescription)
    capture("iPhone-PremiumFill")
    tap("Show controls")
    tap("Fit")
    tap("Show controls")
    XCTAssertTrue(app.buttons["Fill"].exists)
    tap("Feeds")
    XCTAssertTrue(app.buttons["premium-feed"].waitForExistence(timeout: 8))
    tap("Close Premium")
    tap("Close Premium")
    app.terminate()
    launch(["--premium-linked"])
    tap("Settings")
    tap("premium-open")
    tap("premium-game")
    XCTAssertTrue(app.buttons["premium-feed"].waitForExistence(timeout: 10), app.debugDescription)
    capture("iPhone-PremiumFeeds")
    tap("Close Premium")
    tap("premium-website")
    XCTAssertTrue(app.buttons["site-v2.streameast.ph"].waitForExistence(timeout: 6))
    tap("site-streameast.ph")
    XCTAssertTrue(app.buttons["premium-game"].waitForExistence(timeout: 10))
    tap("premium-signout")
    tap("Sign out")
    XCTAssertTrue(app.buttons["premium-open"].waitForExistence(timeout: 10))
  }

  func testPremiumPlaylistFromGameSignIn() {
    launch(["--premium-linked", "--premium-login-loop", "--premium-playlist"])
    tap("Settings")
    tap("premium-open")
    tap("premium-game")
    XCTAssertTrue(app.buttons["premium-retry"].waitForExistence(timeout: 16), app.debugDescription)
    XCTAssertFalse(app.staticTexts["premium-code"].exists)
    capture("iPhone-PremiumLogin")
    tap("premium-playlist")
    XCTAssertTrue(
      app.buttons["premium-channel"].firstMatch.waitForExistence(timeout: 6), app.debugDescription)
    capture("iPhone-PremiumPlaylist")
    tap("premium-channel")
    XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 12), app.debugDescription)
  }

  func testPremiumPlaylistSetup() {
    launch([])
    tap("Settings")
    tap("premium-settings-playlist")
    XCTAssertTrue(
      app.buttons["Connect playlist"].waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertFalse(app.buttons["Connect playlist"].isEnabled)
    capture("iPhone-PremiumSetup")
  }
}
