import AVFoundation
import Foundation
import Testing
@testable import GYANLive

struct PlaybackManagerTests {
    @Test func failureOnlyStopsThePlayerThatOwnsTheLooperItem() async throws {
        let url = try await TestVideo.write()
        defer { try? FileManager.default.removeItem(at: url) }
        let first = PlaybackManager(), second = PlaybackManager()
        defer { first.stop(); second.stop() }
        try await first.load(url: url)
        try await second.load(url: url)
        first.play()
        second.play()
        try await TestWait.until { !first.player.items().isEmpty && !second.player.items().isEmpty }
        let failedItem = try #require(first.player.items().first)
        NotificationCenter.default.post(name: AVPlayerItem.failedToPlayToEndTimeNotification,
                                        object: failedItem)
        try await TestWait.until { first.state.isFailed }
        #expect(second.state == .playing)
        #expect(second.player.rate > 0)
    }

    @Test func queuedFailureCannotPoisonAStoppedPlayer() async throws {
        let url = try await TestVideo.write()
        defer { try? FileManager.default.removeItem(at: url) }
        let manager = PlaybackManager()
        try await manager.load(url: url)
        manager.play()
        try await TestWait.until { !manager.player.items().isEmpty }
        let item = try #require(manager.player.items().first)
        NotificationCenter.default.post(name: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
        manager.stop()
        // Allow the callback's MainActor task to run after stop.
        try await Task.sleep(for: .milliseconds(30))
        #expect(manager.state == .idle)
    }

    @Test func defaultsAreWallpaperSafe() {
        let manager = PlaybackManager()
        #expect(manager.player.preventsDisplaySleepDuringVideoPlayback == false)
        #expect(manager.player.isMuted == true)
        #expect(manager.state == .idle)
    }

    @Test func missingFileFails() async {
        let manager = PlaybackManager()
        await #expect(throws: (any Error).self) {
            try await manager.load(url: URL(fileURLWithPath: "/nonexistent/clip.mp4"))
        }
        #expect(manager.state.isFailed)
    }

    @Test func loadsPlaysPausesAndStops() async throws {
        let url = try await TestVideo.write()
        defer { try? FileManager.default.removeItem(at: url) }

        let manager = PlaybackManager()
        var seen: [PlaybackState] = []
        manager.onStateChange = { seen.append($0) }

        try await manager.load(url: url)
        manager.play()
        #expect(manager.state == .playing)
        #expect(manager.player.rate > 0)

        manager.pause()
        #expect(manager.state == .paused)
        #expect(manager.player.rate == 0)

        manager.stop()
        #expect(manager.state == .idle)
        #expect(seen == [.loading, .playing, .paused, .idle])
    }

    @Test func reducedQualityCapsResolution() async throws {
        let url = try await TestVideo.write()
        defer { try? FileManager.default.removeItem(at: url) }

        let manager = PlaybackManager()
        try await manager.load(url: url)
        try await Task.sleep(for: .milliseconds(30))  // looper enqueues copies on the next turn
        manager.maximumResolution = CGSize(width: 32, height: 32)

        // The cap must reach the copies the looper actually plays.
        #expect(!manager.player.items().isEmpty)
        for queued in manager.player.items() {
            #expect(queued.preferredMaximumResolution == CGSize(width: 32, height: 32))
        }
        manager.stop()
    }

    @Test func capSetBeforeLoadReachesQueuedItems() async throws {
        let url = try await TestVideo.write()
        defer { try? FileManager.default.removeItem(at: url) }

        let manager = PlaybackManager()
        manager.maximumResolution = CGSize(width: 16, height: 16)
        try await manager.load(url: url)
        try await Task.sleep(for: .milliseconds(30))
        #expect(!manager.player.items().isEmpty)
        for queued in manager.player.items() {
            #expect(queued.preferredMaximumResolution == CGSize(width: 16, height: 16))
        }
        manager.stop()
    }
}
