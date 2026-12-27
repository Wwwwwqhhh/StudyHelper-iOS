import XCTest
import Vision

// Retry the same signed products on a fresh hosted simulator.
final class CloudUITests: XCTestCase {
    @MainActor
    func testNavigation() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let home = ["历史会话", "模拟对话", "你可以做什么", "发送消息给学伴"]
        let timetable = ["尚未导入课表", "还没到这里", "导入课表", "你的课程"]
        app.launch()
        try checkPage("home", home)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 4)
        try openFromSystem("schedule", app)
        try checkPage("schedule", timetable)
        app.terminate()
        try openFromSystem("next", app)
        try checkPage("next-cold", timetable)
        app.terminate()
        app.launch()
        try checkPage("restart", home)
    }

    @MainActor
    private func openFromSystem(_ route: String, _ app: XCUIApplication) throws {
        // The host delivers a real OS URL, preserving the current process for warm links.
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent("studyhelper-\(route).request")
        try Data().write(to: marker, options: .atomic)
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let confirm = board.buttons.matching(NSPredicate(format: "label IN %@", ["Open", "打开"])).firstMatch
        if confirm.waitForExistence(timeout: 12) { confirm.tap() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 35), "Failed to foreground for \(route)")
    }

    @MainActor
    private func checkPage(_ name: String, _ labels: [String]) throws {
        for attempt in 1...5 {
            Thread.sleep(forTimeInterval: 5)
            let screen = XCUIScreen.main.screenshot()
            let request = VNRecognizeTextRequest()
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.recognitionLevel = .accurate
            try VNImageRequestHandler(data: screen.pngRepresentation).perform([request])
            let text = (request.results ?? []).compactMap {
                $0.topCandidates(1).first?.string
            }.joined().filter { !$0.isWhitespace }
            let prompt = text.contains("Openin") || text.contains("CancelOpen") || text.contains("取消打开")
            if prompt && text.contains("课间学伴") && attempt < 5 {
                let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
                board.coordinate(withNormalizedOffset: CGVector(dx: 0.67, dy: 0.55)).tap()
                continue
            }
            let matches = !prompt && labels.contains { text.contains($0) }
            if matches || attempt == 5 {
                let attachment = XCTAttachment(screenshot: screen)
                attachment.name = name
                attachment.lifetime = .keepAlways
                add(attachment)
                XCTAssertTrue(matches, "Unexpected page \(name): \(text)")
                print("Checked \(name): \(text)")
                return
            }
        }
    }
}
