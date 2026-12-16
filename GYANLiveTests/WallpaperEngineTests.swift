import AppKit
import Testing
@testable import GYANLive

/// Fake display source the engine can be driven with.
private final class FakeDisplays: DisplaySource {
    var displays: [Display]
    var onChange: ((DisplayChange) -> Void)?

    init(_ displays: [Display]) { self.displays = displays }

    /// Replace the display list and emit the diff, like DisplayManager.refresh().
    func change(to new: [Display]) {
        let change = DisplayManager.diff(old: displays, new: new)
        displays = new
        onChange?(change)
    }
}

/// Renderer that records what the engine asks of it.
private final class CountingRenderer: WallpaperRenderer {
    var views = 0
    var plays = 0
    var pauses = 0
    var stops = 0
    var lastScaling: ScalingMode?
    var lastMaxPixelSize: CGSize?

    func makeView(for display: Display) -> NSView {
        views += 1
        return NSView(frame: CGRect(origin: .zero, size: display.frame.size))
    }
    func play() { plays += 1 }
    func pause() { pauses += 1 }
    func stop() { stops += 1 }
    func apply(maxPixelSize: CGSize) { lastMaxPixelSize = maxPixelSize }
    func apply(_ scaling: ScalingMode) { lastScaling = scaling }
}

struct WallpaperEngineTests {
    private let a = Display(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), scale: 2)
    private let b = Display(id: 2, frame: CGRect(x: 1470, y: 0, width: 1920, height: 1080), scale: 1)

    @Test func startsOneSurfacePerDisplayAndPlays() {
        let displays = FakeDisplays([a, b])
        let engine = WallpaperEngine(displays: displays)
        let renderer = CountingRenderer()

        engine.set(renderer, for: .all)
        #expect(engine.surfaceCount == 2)
        #expect(renderer.views == 2)
        #expect(renderer.plays == 1)

        engine.stop()
        #expect(engine.surfaceCount == 0)
        #expect(renderer.stops == 1)
        #expect(engine.isRunning == false)
    }

    @Test func addsAndRemovesSurfacesWithDisplays() {
        let displays = FakeDisplays([a])
        let engine = WallpaperEngine(displays: displays)
        let renderer = CountingRenderer()
        engine.set(renderer, for: .all)
        #expect(engine.surfaceCount == 1)

        displays.change(to: [a, b])
        #expect(engine.surfaceCount == 2)
        #expect(renderer.views == 2)

        displays.change(to: [b])
        #expect(engine.surfaceCount == 1)
        engine.stop()
    }

    @Test func ignoresAddedDisplaysWhileStopped() {
        let displays = FakeDisplays([a])
        let engine = WallpaperEngine(displays: displays)
        displays.change(to: [a, b])
        #expect(engine.surfaceCount == 0)
    }

    @Test func resizeKeepsSurfaceButScaleChangeRebuildsIt() {
        let displays = FakeDisplays([a])
        let engine = WallpaperEngine(displays: displays)
        let renderer = CountingRenderer()
        engine.set(renderer, for: .all)

        let moved = Display(id: a.id, frame: a.frame.offsetBy(dx: 0, dy: 50), scale: a.scale)
        displays.change(to: [moved])
        #expect(engine.surfaceCount == 1)
        #expect(renderer.views == 1)

        let rescaled = Display(id: a.id, frame: a.frame, scale: 1)
        displays.change(to: [rescaled])
        #expect(engine.surfaceCount == 1)
        #expect(renderer.views == 2)
        engine.stop()
    }

    @Test func rememberedSettingsApplyToLaterRenderer() {
        let engine = WallpaperEngine(displays: FakeDisplays([a]))
        engine.apply(.reduced)
        engine.apply(ScalingMode.fit)

        let renderer = CountingRenderer()
        engine.set(renderer, for: .all)
        #expect(renderer.lastMaxPixelSize == WallpaperEngine.reducedPixelCap)
        #expect(renderer.lastScaling == .fit)
        engine.stop()
    }

    @Test func pixelCapIsLargestDisplayInPixels() {
        // a is 1470x956 @2x = 2940x1912 px, b is 1920x1080 @1x. a wins by area.
        let displays = FakeDisplays([a, b])
        let engine = WallpaperEngine(displays: displays)
        #expect(engine.maxPixelSize == CGSize(width: 2940, height: 1912))

        displays.change(to: [b])
        #expect(engine.maxPixelSize == CGSize(width: 1920, height: 1080))

        engine.apply(.reduced)
        #expect(engine.maxPixelSize == CGSize(width: 1280, height: 720))
    }

    @Test func pixelCapIsReappliedWhenDisplaysChange() {
        let displays = FakeDisplays([b])
        let engine = WallpaperEngine(displays: displays)
        let renderer = CountingRenderer()
        engine.set(renderer, for: .all)
        #expect(renderer.lastMaxPixelSize == CGSize(width: 1920, height: 1080))

        displays.change(to: [a, b])
        #expect(renderer.lastMaxPixelSize == CGSize(width: 2940, height: 1912))
        engine.stop()
    }

    @Test func overrideReplacesOnlyItsDisplay() {
        let displays = FakeDisplays([a, b])
        let engine = WallpaperEngine(displays: displays)
        let base = CountingRenderer()
        engine.set(base, for: .all)
        #expect(base.views == 2)

        let special = CountingRenderer()
        engine.set(special, for: .display(uuid: b.uuid))
        #expect(engine.surfaceCount == 2)
        #expect(special.views == 1)
        #expect(base.views == 2)          // a's surface untouched, b rebuilt with special

        engine.clear(.display(uuid: b.uuid))
        #expect(special.stops == 1)
        #expect(base.views == 3)          // b rebuilt with the default again

        engine.stop()
    }

    @Test func overrideSurvivesDefaultChange() {
        let displays = FakeDisplays([a, b])
        let engine = WallpaperEngine(displays: displays)
        let special = CountingRenderer()
        engine.set(special, for: .display(uuid: b.uuid))
        #expect(engine.surfaceCount == 1)   // only b has content

        let base = CountingRenderer()
        engine.set(base, for: .all)
        #expect(engine.surfaceCount == 2)
        #expect(base.views == 1)            // only a
        #expect(special.views == 1)         // b untouched
        engine.stop()
    }

    @Test func addedDisplayUsesItsOverride() {
        let displays = FakeDisplays([a])
        let engine = WallpaperEngine(displays: displays)
        let base = CountingRenderer(), special = CountingRenderer()
        engine.set(base, for: .all)
        engine.set(special, for: .display(uuid: b.uuid))
        displays.change(to: [a, b])
        #expect(special.views == 1)
        #expect(base.views == 1)
        engine.stop()
    }

    @Test func pauseAndResumeForwardToRenderer() {
        let engine = WallpaperEngine(displays: FakeDisplays([a]))
        let renderer = CountingRenderer()
        engine.set(renderer, for: .all)
        engine.pause()
        engine.resume()
        #expect(renderer.pauses == 1)
        #expect(renderer.plays == 2)
        engine.stop()
    }
}

struct EngineVisibilityTests {
    @Test func visibleIfAnySurfaceIsVisible() {
        #expect(WallpaperEngine.anyVisible([[], [.visible]]) == true)
        #expect(WallpaperEngine.anyVisible([[], []]) == false)
        #expect(WallpaperEngine.anyVisible([]) == false)
    }
}
