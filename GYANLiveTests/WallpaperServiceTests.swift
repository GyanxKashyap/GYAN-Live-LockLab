import AppKit
import Testing
@testable import GYANLive

private final class NoDisplays: DisplaySource {
    var displays: [Display] = []
    var onChange: ((DisplayChange) -> Void)?
}

struct WallpaperServiceTests {
    private func writeImage(in directory: URL, name: String) throws -> URL {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let url = directory.appendingPathComponent(name)
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)
        return url
    }

    @Test(arguments: [false, true])
    func removalDuringImportDoesNotRestorePreferences(overrideOnly: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let image = try writeImage(in: root, name: "image.png")
        let gate = ControlledImport()
        defer { gate.finishAll() }
        let store = WallpaperStore(directory: root.appendingPathComponent("store"),
                                   copyFile: { try await gate.copy($0, to: $1) })
        let state = AppState()
        let configuration = ConfigurationManager(store: InMemorySettingsStore())
        let performance = PerformanceManager(configuration: configuration.configuration)
        let engine = WallpaperEngine(displays: NoDisplays())
        defer { engine.stop() }
        let service = WallpaperService(engine: engine, state: state, configuration: configuration,
                                       performance: performance, store: store,
                                       makeBookmark: { _ in throw CocoaError(.fileReadNoPermission) })
        let slot: WallpaperSlot = overrideOnly ? .display(uuid: "external") : .all
        service.chooseWallpaper(url: image, for: slot)
        try await TestWait.until { gate.hasStarted("image.png") }
        if overrideOnly { service.removeOverride(for: "external") } else { service.remove() }
        gate.finish("image.png")
        try await Task.sleep(for: .milliseconds(30))
        #expect(configuration.importedWallpaperName(for: slot) == nil)
        #expect(configuration.overrideDisplayUUIDs.isEmpty)
        #expect(store.importedURL(named: "image.png", slot: slot) == nil)
        #expect(!state.hasAnyWallpaper)
        #expect(state.problem == nil)
    }

    @Test func replacingImportKeepsTheLatestPreferences() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try writeImage(in: root, name: "first.png")
        let second = try writeImage(in: root, name: "second.png")
        let gate = ControlledImport()
        defer { gate.finishAll() }
        let store = WallpaperStore(directory: root.appendingPathComponent("store"),
                                   copyFile: { try await gate.copy($0, to: $1) })
        let state = AppState()
        let configuration = ConfigurationManager(store: InMemorySettingsStore())
        let performance = PerformanceManager(configuration: configuration.configuration)
        let engine = WallpaperEngine(displays: NoDisplays())
        defer { engine.stop() }
        let service = WallpaperService(engine: engine, state: state, configuration: configuration,
                                       performance: performance, store: store,
                                       makeBookmark: { _ in throw CocoaError(.fileReadNoPermission) })
        service.pause()
        #expect(performance.state == .suspended(.userPaused))
        service.chooseWallpaper(url: first)
        #expect(!state.userPaused)
        #expect(!configuration.isPaused)
        #expect(performance.state.isActive)
        try await TestWait.until { gate.hasStarted("first.png") }
        service.chooseWallpaper(url: second)
        try await TestWait.until { gate.hasStarted("second.png") }
        gate.finish("second.png")
        try await TestWait.until { configuration.importedWallpaperName(for: .all) == "second.png" }
        gate.finish("first.png")
        try await Task.sleep(for: .milliseconds(30))
        #expect(configuration.importedWallpaperName(for: .all) == "second.png")
        #expect(store.importedURL(named: "second.png", slot: .all) != nil)
        #expect(state.wallpaper == .image(second))
        #expect(state.problem == nil)
    }

    @Test func overrideOnlyVideoRestoresPausedAndCanResume() async throws {
        let video = try await TestVideo.write()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: video)
            try? FileManager.default.removeItem(at: root)
        }
        let store = WallpaperStore(directory: root)
        let slot = WallpaperSlot.display(uuid: "external")
        let copy = try await store.importCopy(of: video, slot: slot)
        let configuration = ConfigurationManager(store: InMemorySettingsStore())
        configuration.setImportedWallpaperName(copy.lastPathComponent, for: slot)
        configuration.isPaused = true
        let state = AppState()
        let performance = PerformanceManager(configuration: configuration.configuration)
        let engine = WallpaperEngine(displays: NoDisplays())
        defer { engine.stop() }
        performance.onStateChange = { decision in
            if decision.isActive { engine.resume() } else { engine.pause() }
        }
        let service = WallpaperService(engine: engine, state: state, configuration: configuration,
                                       performance: performance, store: store)
        service.restoreSavedWallpapers()
        try await TestWait.until { state.overrides["external"] != nil }
        #expect(state.wallpaper == nil)
        #expect(state.userPaused)
        #expect(state.playback == .paused)
        #expect(performance.state == .suspended(.userPaused))
        service.resume()
        #expect(state.playback == .playing)
        #expect(!configuration.isPaused)
    }
}
