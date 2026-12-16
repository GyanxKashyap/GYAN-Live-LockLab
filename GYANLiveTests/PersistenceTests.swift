import Foundation
import Testing
@testable import GYANLive

struct PersistenceTests {
    @Test func configurationSavesAndReloads() {
        let store = InMemorySettingsStore()
        let first = ConfigurationManager(store: store)
        first.configuration.scaling = .fit
        first.configuration.performanceMode = .quality

        let second = ConfigurationManager(store: store)
        #expect(second.configuration.scaling == .fit)
        #expect(second.configuration.performanceMode == .quality)
    }

    @Test func corruptConfigurationFallsBackToDefaults() {
        let store = InMemorySettingsStore()
        store.set(Data("{not json".utf8), forKey: "configuration")
        let manager = ConfigurationManager(store: store)
        #expect(manager.configuration == AppConfiguration())
    }

    @Test func wallpaperBookmarkAndPausedRoundTrip() {
        let store = InMemorySettingsStore()
        let manager = ConfigurationManager(store: store)
        #expect(manager.wallpaperBookmark(for: .all) == nil)
        #expect(manager.isPaused == false)

        manager.setWallpaperBookmark(Data([1, 2, 3]), for: .all)
        manager.isPaused = true
        #expect(ConfigurationManager(store: store).wallpaperBookmark(for: .all) == Data([1, 2, 3]))
        #expect(ConfigurationManager(store: store).isPaused == true)

        manager.setWallpaperBookmark(nil, for: .all)
        manager.isPaused = false
        #expect(manager.wallpaperBookmark(for: .all) == nil)
        #expect(manager.isPaused == false)
    }

    @Test func bookmarkRoundTripsToSameFile() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gyanlive-bookmark-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let data = try BookmarkService.makeBookmark(for: url)
        let resolved = try BookmarkService.resolve(data)
        #expect(resolved.url.standardizedFileURL.path == url.standardizedFileURL.path)
        #expect(resolved.isStale == false)
    }

    @Test func bookmarkToDeletedFileFails() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gyanlive-bookmark-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: url)
        let data = try BookmarkService.makeBookmark(for: url)
        try FileManager.default.removeItem(at: url)

        #expect(throws: (any Error).self) { try BookmarkService.resolve(data) }
    }
}
