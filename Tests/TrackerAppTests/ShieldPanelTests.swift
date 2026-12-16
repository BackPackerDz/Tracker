import AppKit
import XCTest
import TrackerCore
@testable import Tracker

final class ShieldPanelTests: XCTestCase {
    @MainActor
    func testFocusPanelCanPresentResizeAndDismissWithoutActivating() async throws {
        _ = NSApplication.shared
        let model = TrackerModel(store: try History(path: ":memory:"), activitySource: { _ in nil })
        let shield = FocusShield(model: model)
        defer { shield.hide() }
        let left = NSScreen.screens.map(\.frame.minX).min() ?? 0
        let rect = NSRect(x: left - 1400, y: 0, width: 720, height: 480)
        let key = NSApp.keyWindow
        XCTAssertTrue(shield.present(in: rect))
        let panel = try XCTUnwrap(NSApp.windows.first { $0.title == "Tracker · Focus" && $0.isVisible })
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        let smaller = rect.insetBy(dx: 32, dy: 16)
        XCTAssertTrue(shield.present(in: smaller))
        XCTAssertEqual(panel.frame.size, smaller.size)
        XCTAssertTrue(NSApp.keyWindow === key)
        shield.hide()
        XCTAssertFalse(panel.isVisible)
    }
}
