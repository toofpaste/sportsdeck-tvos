import XCTest
final class RemoteTests:XCTestCase {
    func testHomeAndRemote(){
        let app=XCUIApplication()
        app.launchArguments=["--demo"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Live Now"].firstMatch.waitForExistence(timeout:20))
        let remote=XCUIRemote.shared
        let watch=app.buttons["primary-watch"]
        XCTAssertTrue(watch.waitForExistence(timeout:6))
        let capture=XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        capture.name="SportsDeck-Home"
        capture.lifetime = .keepAlways;add(capture)
        if !watch.hasFocus {remote.press(.down)}
        if !watch.hasFocus {remote.press(.up)}
        if !watch.hasFocus {remote.press(.left)}
        XCTAssertTrue(watch.hasFocus,app.debugDescription)
        remote.press(.select)
        XCTAssertTrue(app.buttons["Add game"].waitForExistence(timeout:12))
        remote.press(.menu)
        XCTAssertTrue(watch.waitForExistence(timeout:8))
        remote.press(.down)
        remote.press(.right)
        XCTAssertTrue(app.buttons.count>0)
    }
}
