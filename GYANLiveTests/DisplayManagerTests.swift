import Testing
import CoreGraphics
@testable import GYANLive

/// Tests for the pure diff. Fill in the bodies once DisplayManager.diff is implemented.
struct DisplayManagerTests {
    private let a = Display(id: 1, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), scale: 2)
    private let b = Display(id: 2, frame: CGRect(x: 1920, y: 0, width: 2560, height: 1440), scale: 1)

    @Test func noChangeWhenIdentical() {
        #expect(DisplayManager.diff(old: [a, b], new: [a, b]).isEmpty)
    }

    @Test func detectsAdded() {
        let change = DisplayManager.diff(old: [a], new: [a, b])
        #expect(change.added == [b] && change.removed.isEmpty && change.updated.isEmpty)
    }

    @Test func detectsRemoved() {
        let change = DisplayManager.diff(old: [a, b], new: [a])
        #expect(change.removed == [b] && change.added.isEmpty && change.updated.isEmpty)
    }

    @Test func detectsUpdatedFrame() {
        let moved = Display(id: b.id, frame: b.frame.offsetBy(dx: 0, dy: 100), scale: b.scale)
        let change = DisplayManager.diff(old: [a, b], new: [a, moved])
        #expect(change.updated == [moved] && change.added.isEmpty && change.removed.isEmpty)
    }
}
