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

extension RemoteTests {
  func testStreamEastMenu() {
    let app = XCUIApplication()
    app.launchArguments = ["--demo", "--embed-fixture"]
    app.launch()
    let watch = app.buttons["web-watch"].firstMatch
    XCTAssertTrue(watch.waitForExistence(timeout: 20))
    let remote = XCUIRemote.shared
    if !watch.hasFocus { remote.press(.down) }
    if !watch.hasFocus { remote.press(.left) }
    XCTAssertTrue(watch.hasFocus)
    remote.press(.select)
    let servers = app.buttons["Servers"]
    XCTAssertTrue(servers.waitForExistence(timeout: 9))
    for _ in 0..<4 where !servers.hasFocus { remote.press(.right) }
    XCTAssertTrue(servers.hasFocus)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Automatic server selection"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["Stars • EN • Online"].exists)
    XCTAssertTrue(app.buttons["Waves • EN • Online"].exists)
    let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    capture.name = "StreamEast-Servers"
    capture.lifetime = .keepAlways
    add(capture)
  }
}

extension RemoteTests {
  func testTVWebKitCapabilities() throws {
    let app = XCUIApplication()
    app.launchArguments = ["--demo", "--embed-fixture", "--tv-web-probe"]
    app.launch()
    let watch = app.buttons["web-watch"].firstMatch
    XCTAssertTrue(watch.waitForExistence(timeout: 20))
    let remote = XCUIRemote.shared
    if !watch.hasFocus { remote.press(.down) }
    if !watch.hasFocus { remote.press(.left) }
    XCTAssertTrue(watch.hasFocus)
    remote.press(.select)
    let result = app.staticTexts.matching(
      NSPredicate(
        format: "label BEGINSWITH 'WebKit probe ' OR label BEGINSWITH 'Web player unsupported'")
    ).firstMatch
    XCTAssertTrue(result.waitForExistence(timeout: 25), app.debugDescription)
    print("TV media probe (mobile, HLS, MSE, MMS) = \(result.label)")
    if result.label.hasPrefix("Web player unsupported") {
      throw XCTSkip("Simulator has no usable embedded browser")
    }
    XCTAssertTrue(result.label.hasPrefix("WebKit probe 1"))
  }
}

extension RemoteTests {
  func testFormatRetryAndHandoff() {
    let app = XCUIApplication()
    app.launchArguments = ["--demo", "--embed-fixture", "--format-error"]
    app.launch()
    let watch = app.buttons["web-watch"].firstMatch
    XCTAssertTrue(watch.waitForExistence(timeout: 20))
    let remote = XCUIRemote.shared
    if !watch.hasFocus { remote.press(.down) }
    if !watch.hasFocus { remote.press(.left) }
    XCTAssertTrue(watch.hasFocus)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Choose another server"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["Apple TV • HLS"].exists)
    XCTAssertTrue(app.staticTexts["Scan with iPhone"].exists)
    XCTAssertFalse(app.buttons["Watch matched TV feed"].exists)
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = "Format-recovery"
    shot.lifetime = .keepAlways
    add(shot)
    remote.press(.menu)
    XCTAssertTrue(watch.waitForExistence(timeout: 6))
  }
}

extension RemoteTests {
  func testNativeWebVideo() throws {
    let app = XCUIApplication()
    app.launchArguments = ["--demo", "--embed-fixture", "--tv-hls-probe"]
    app.launch()
    let watch = app.buttons["web-watch"].firstMatch
    XCTAssertTrue(watch.waitForExistence(timeout: 20))
    let remote = XCUIRemote.shared
    if !watch.hasFocus { remote.press(.down) }
    if !watch.hasFocus { remote.press(.left) }
    XCTAssertTrue(watch.hasFocus)
    remote.press(.select)
    let result = app.staticTexts.matching(
      NSPredicate(
        format: "label BEGINSWITH 'HLS test ' OR label BEGINSWITH 'Web player unsupported'")
    ).firstMatch
    XCTAssertTrue(result.waitForExistence(timeout: 30), app.debugDescription)
    print("Native video result = \(result.label)")
    if result.label == "HLS test nofixture" || result.label.hasPrefix("Web player unsupported") {
      throw XCTSkip("Needs the loopback fixture in scripts/ci/build-tvos.sh and tvOS WebKit")
    }
    XCTAssertEqual(result.label, "HLS test decoded")
    let audio = app.buttons["web-sound"]
    func checkAudio(_ value: String) {
      let status = app.buttons.matching(
        NSPredicate(format: "identifier == 'web-sound' AND value == %@", value)
      ).firstMatch
      // A simulator may reload the loopback HLS asset while changing audio.
      // Wait for the media state, including the first decoded frame after the reload.
      XCTAssertTrue(status.waitForExistence(timeout: 16), app.debugDescription)
    }
    func capture(_ name: String) {
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
    }
    // Wait for the HTMLVideoElement to report the new state, not just the tap.
    checkAudio("Sound on")
    for _ in 0..<2 where !audio.hasFocus { remote.press(.right) }
    XCTAssertTrue(audio.hasFocus, app.debugDescription)
    remote.press(.select)
    checkAudio("Muted")
    capture("Muted")
    remote.press(.select)
    checkAudio("Sound on")
    remote.press(.right)
    let expand = app.buttons["Fullscreen"]
    XCTAssertTrue(expand.hasFocus)
    capture("TV-controls")
    remote.press(.select)
    let reveal = app.buttons["Show controls"]
    XCTAssertTrue(reveal.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertFalse(audio.exists)
    capture("Native-HLS")
    remote.press(.select)
    XCTAssertTrue(audio.waitForExistence(timeout: 6), app.debugDescription)
    checkAudio("Sound on")
    for _ in 0..<3 where !expand.hasFocus { remote.press(.right) }
    XCTAssertTrue(expand.hasFocus)
    remote.press(.select)
    XCTAssertTrue(reveal.waitForExistence(timeout: 6))
    remote.press(.menu)
    XCTAssertTrue(audio.waitForExistence(timeout: 6))
    remote.press(.menu)
    XCTAssertTrue(watch.waitForExistence(timeout: 6))
  }
}

extension RemoteTests {
  private func openPremium(_ flags: [String]) -> XCUIApplication {
    let app = XCUIApplication()
    let remote = XCUIRemote.shared
    app.launchArguments = ["--demo", "--embed-fixture"] + flags
    app.launch()
    let watch = app.buttons["web-watch"].firstMatch
    XCTAssertTrue(watch.waitForExistence(timeout: 20))
    if !watch.hasFocus { remote.press(.down) }
    if !watch.hasFocus { remote.press(.left) }
    let entry = app.buttons["premium-open"].firstMatch
    XCTAssertTrue(entry.waitForExistence(timeout: 8), app.debugDescription)
    for _ in 0..<3 where !entry.hasFocus { remote.press(.right) }
    XCTAssertTrue(entry.hasFocus, app.debugDescription)
    remote.press(.select)
    return app
  }

  private func openPremiumError() -> XCUIApplication {
    let app = openPremium(["--premium-linked", "--premium-recovery"])
    let retry = app.buttons["premium-retry"]
    XCTAssertTrue(retry.waitForExistence(timeout: 16), app.debugDescription)
    XCTAssertTrue(app.buttons["premium-signout"].exists, app.debugDescription)
    XCTAssertTrue(retry.wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
    return app
  }

  func testPremiumRetryKeepsAccount() {
    let app = openPremiumError()
    let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    capture.name = "Premium-Recovery"
    capture.lifetime = .keepAlways
    add(capture)
    XCUIRemote.shared.press(.select)
    let game = app.buttons["premium-game"].firstMatch
    XCTAssertTrue(game.waitForExistence(timeout: 12), app.debugDescription)
    XCTAssertTrue(app.buttons["premium-signout"].exists, app.debugDescription)
    XCTAssertFalse(app.staticTexts["premium-code"].exists, app.debugDescription)
    XCTAssertTrue(
      app.staticTexts["StreamEast checks Premium access when you choose a game."].exists,
      app.debugDescription)
    XCTAssertTrue(
      app.staticTexts["No exact live match. Choose a game below."].exists, app.debugDescription)
    let restored = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    restored.name = "Premium-Restored"
    restored.lifetime = .keepAlways
    add(restored)
    let remote = XCUIRemote.shared
    if !game.hasFocus { remote.press(.down) }
    if !game.hasFocus { remote.press(.down) }
    remote.press(.select)
    XCTAssertTrue(
      app.buttons["premium-feed"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
  }

  func testPremiumNewCodeFromError() {
    let app = openPremiumError()
    let remote = XCUIRemote.shared
    remote.press(.up)
    XCTAssertTrue(app.buttons["premium-website"].hasFocus, app.debugDescription)
    remote.press(.down)
    let newCode = app.buttons["premium-new-code"]
    if app.buttons["premium-retry"].hasFocus { remote.press(.right) }
    XCTAssertTrue(newCode.hasFocus, app.debugDescription)
    remote.press(.left)
    XCTAssertTrue(app.buttons["premium-retry"].hasFocus, app.debugDescription)
    remote.press(.right)
    XCTAssertTrue(newCode.hasFocus, app.debugDescription)
    remote.press(.select)
    XCTAssertTrue(
      app.staticTexts["premium-code"].waitForExistence(timeout: 10), app.debugDescription)
  }

  func testPremiumGameLoginLoopToNativePlayer() {
    let app = openPremium(["--premium-linked", "--premium-login-loop", "--premium-playlist"])
    let remote = XCUIRemote.shared
    let game = app.buttons["premium-game"].firstMatch
    XCTAssertTrue(game.waitForExistence(timeout: 15), app.debugDescription)
    if !game.hasFocus { remote.press(.down) }
    if !game.hasFocus { remote.press(.down) }
    remote.press(.select)
    let retry = app.buttons["premium-retry"]
    XCTAssertTrue(retry.waitForExistence(timeout: 18), app.debugDescription)
    XCTAssertTrue(retry.wait(for: \.hasFocus, toEqual: true, timeout: 4), app.debugDescription)
    XCTAssertFalse(app.staticTexts["premium-code"].exists, app.debugDescription)
    let error = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    error.name = "Premium-GameLogin"
    error.lifetime = .keepAlways
    add(error)
    remote.press(.down)
    XCTAssertTrue(app.buttons["premium-playlist"].hasFocus, app.debugDescription)
    remote.press(.select)
    let channel = app.buttons["premium-channel"].firstMatch
    XCTAssertTrue(channel.waitForExistence(timeout: 10), app.debugDescription)
    let picker = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    picker.name = "Premium-Playlist"
    picker.lifetime = .keepAlways
    add(picker)
    if !channel.hasFocus { remote.press(.down) }
    if !channel.hasFocus { remote.press(.down) }
    remote.press(.select)
    XCTAssertTrue(app.buttons["Add game"].waitForExistence(timeout: 12), app.debugDescription)
  }

  func testPremiumPlaylistSetupFromError() {
    let app = openPremiumError()
    let remote = XCUIRemote.shared
    remote.press(.down)
    XCTAssertTrue(app.buttons["premium-playlist"].hasFocus, app.debugDescription)
    remote.press(.select)
    XCTAssertTrue(
      app.buttons["Connect playlist"].waitForExistence(timeout: 9), app.debugDescription)
    XCTAssertFalse(app.buttons["Connect playlist"].isEnabled)
    let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    capture.name = "Premium-PlaylistSetup"
    capture.lifetime = .keepAlways
    add(capture)
  }

  func testPremiumSignInAndGames() {
    let app = openPremium(["--premium-transition"])
    let remote = XCUIRemote.shared
    XCTAssertTrue(
      app.staticTexts["premium-code"].waitForExistence(timeout: 15), app.debugDescription)
    let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    capture.name = "Premium-SignIn"
    capture.lifetime = .keepAlways
    add(capture)
    // Only a verified approval dismisses the account screen. The next
    // selection must use the same browser and open the member feed first.
    let watch = app.buttons["premium-watch"].firstMatch
    XCTAssertTrue(watch.waitForExistence(timeout: 32), app.debugDescription)
    XCTAssertFalse(app.staticTexts["premium-code"].exists)
    XCTAssertFalse(app.buttons["premium-game"].firstMatch.exists)
    XCTAssertTrue(app.buttons["web-watch"].firstMatch.exists)
    if !watch.hasFocus { remote.press(.down) }
    for _ in 0..<3 where !watch.hasFocus { remote.press(.left) }
    XCTAssertTrue(watch.hasFocus, app.debugDescription)
    let schedule = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    schedule.name = "Premium-Home"
    schedule.lifetime = .keepAlways
    add(schedule)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Feeds"].waitForExistence(timeout: 25), app.debugDescription)
    XCTAssertTrue(app.staticTexts["Stars HD"].exists, app.debugDescription)
    XCTAssertTrue(
      app.staticTexts["Press Play to start"].waitForExistence(timeout: 10), app.debugDescription)
    let fullscreen = app.buttons["Fullscreen"]
    for _ in 0..<4 where !fullscreen.hasFocus { remote.press(.right) }
    XCTAssertTrue(fullscreen.hasFocus, app.debugDescription)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Show controls"].waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(app.buttons["Feeds"].exists)
    let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    picture.name = "Premium-Fullscreen"
    picture.lifetime = .keepAlways
    add(picture)
    remote.press(.select)
    XCTAssertTrue(app.buttons["Feeds"].waitForExistence(timeout: 5), app.debugDescription)
    remote.press(.menu)
    let game = app.buttons["premium-game"].firstMatch
    let feed = app.buttons["premium-feed"].firstMatch
    XCTAssertTrue(feed.waitForExistence(timeout: 10), app.debugDescription)
    XCTAssertTrue(feed.label.contains("Stars HD"), app.debugDescription)
    remote.press(.menu)
    XCTAssertTrue(game.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertFalse(feed.exists)
  }
}
