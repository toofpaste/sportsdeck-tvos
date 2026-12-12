import XCTest
final class RemoteTests:XCTestCase {
    func testHomeAndRemote(){
        let app=XCUIApplication()
        app.launchArguments=["--demo"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Live Now"].firstMatch.waitForExistence(timeout:20))
        let remote=XCUIRemote.shared
        remote.press(.down)
        remote.press(.right)
        let capture=XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        capture.lifetime = .keepAlways; add(capture)
        XCTAssertTrue(app.buttons.count>0)
    }
}
