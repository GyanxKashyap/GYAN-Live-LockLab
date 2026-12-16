import AppKit

/// Owns one WallpaperWindow per display and the renderers shown on them:
/// a default renderer plus optional per-display overrides. Knows nothing about video.
final class WallpaperEngine {
    private let displays: any DisplaySource
    private var defaultRenderer: WallpaperRenderer?
    private var overrides: [String: WallpaperRenderer] = [:]   // by display UUID
    private var windows: [CGDirectDisplayID: WallpaperWindow] = [:]

    /// Remembered so a renderer started later gets the current settings.
    private var quality: RenderQuality = .full
    private var scaling: ScalingMode = .fill

    /// Battery Saver decodes no larger than this, whatever the displays are.
    static let reducedPixelCap = CGSize(width: 1280, height: 720)

    var isRunning: Bool { defaultRenderer != nil || !overrides.isEmpty }
    var surfaceCount: Int { windows.count }

    /// True when at least one surface is on screen and not fully covered.
    private(set) var isAnyVisible = true
    var onVisibilityChange: ((Bool) -> Void)?
    private var occlusionToken: NSObjectProtocol?

    init(displays: any DisplaySource) {
        self.displays = displays
        displays.onChange = { [weak self] change in
            self?.handle(change)
        }
        occlusionToken = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
        ) { note in
            guard let window = note.object as? WallpaperWindow else { return }
            MainActor.assumeIsolated { [weak self] in
                guard let self, self.windows[window.display.id] === window else { return }
                self.updateVisibility()
            }
        }
    }

    // MARK: Assignment

    /// Install `renderer` for `slot`, replacing what was there, and rebuild only
    /// the surfaces whose content changed.
    func set(_ renderer: WallpaperRenderer, for slot: WallpaperSlot) {
        let affected = affectedDisplays(for: slot)
        renderer.apply(maxPixelSize: maxPixelSize)
        renderer.apply(scaling)
        replace(slot: slot, with: renderer)
        for display in affected {
            removeWindow(for: display.id)
            makeWindow(for: display)
        }
        renderer.play()
        Log.engine.info("Renderer set for \(slot.key, privacy: .public) on \(affected.count) display(s)")
    }

    /// Clear `slot`. Displays that were using it fall back to the default, or go blank.
    func clear(_ slot: WallpaperSlot) {
        let affected = affectedDisplays(for: slot)
        replace(slot: slot, with: nil)
        for display in affected {
            removeWindow(for: display.id)
            makeWindow(for: display)
        }
        Log.engine.info("Renderer cleared for \(slot.key, privacy: .public)")
    }

    /// Tear everything down. Safe to call when not running.
    func stop() {
        guard isRunning else { return }
        for renderer in allRenderers { renderer.stop() }
        for window in windows.values { window.orderOut(nil) }
        windows.removeAll()
        defaultRenderer = nil
        overrides.removeAll()
        updateVisibility()
        Log.engine.info("Engine stopped")
    }

    private func replace(slot: WallpaperSlot, with renderer: WallpaperRenderer?) {
        switch slot {
        case .all:
            defaultRenderer?.stop()
            defaultRenderer = renderer
        case .display(let uuid):
            overrides[uuid]?.stop()
            overrides[uuid] = renderer
        }
    }

    private func renderer(for display: Display) -> WallpaperRenderer? {
        overrides[display.uuid] ?? defaultRenderer
    }

    /// Displays whose content is decided by `slot`.
    private func affectedDisplays(for slot: WallpaperSlot) -> [Display] {
        switch slot {
        case .all:
            displays.displays.filter { overrides[$0.uuid] == nil }
        case .display(let uuid):
            displays.displays.filter { $0.uuid == uuid }
        }
    }

    private var allRenderers: [WallpaperRenderer] {
        [defaultRenderer].compactMap { $0 } + overrides.values
    }

    // MARK: Playback and settings

    func pause() { for r in allRenderers { r.pause() } }
    func resume() { for r in allRenderers { r.play() } }

    func apply(_ quality: RenderQuality) {
        self.quality = quality
        for r in allRenderers { r.apply(maxPixelSize: maxPixelSize) }
    }

    func apply(_ scaling: ScalingMode) {
        self.scaling = scaling
        for r in allRenderers { r.apply(scaling) }
    }

    /// The largest pixel size any connected display can show, reduced further in Battery Saver.
    var maxPixelSize: CGSize {
        let largest = displays.displays
            .map { CGSize(width: $0.frame.width * $0.scale, height: $0.frame.height * $0.scale) }
            .max { $0.width * $0.height < $1.width * $1.height }
            ?? CGSize(width: 1920, height: 1080)
        guard quality == .reduced else { return largest }
        return CGSize(width: min(largest.width, Self.reducedPixelCap.width),
                      height: min(largest.height, Self.reducedPixelCap.height))
    }

    // MARK: Windows

    private func makeWindow(for display: Display) {
        guard let renderer = renderer(for: display) else { return }
        let view = renderer.makeView(for: display)
        let window = WallpaperWindow(display: display, contentView: view)
        windows[display.id] = window
        window.show()
        Log.engine.debug("Surface created for display \(display.id)")
    }

    private func removeWindow(for id: CGDirectDisplayID) {
        windows[id]?.orderOut(nil)
        windows[id] = nil
    }

    private func handle(_ change: DisplayChange) {
        for display in change.removed {
            removeWindow(for: display.id)
            Log.engine.info("Surface removed for display \(display.id)")
        }
        for display in change.updated {
            guard let window = windows[display.id] else { continue }
            if window.display.scale != display.scale {
                removeWindow(for: display.id)
                makeWindow(for: display)
                Log.engine.info("Surface rebuilt for display \(display.id) (scale changed)")
            } else {
                window.update(to: display)
                Log.engine.info("Surface resized for display \(display.id)")
            }
        }
        guard isRunning else { return }
        for display in change.added where windows[display.id] == nil {
            makeWindow(for: display)
            Log.engine.info("Surface added for display \(display.id)")
        }
        for r in allRenderers { r.apply(maxPixelSize: maxPixelSize) }
    }

    // MARK: Visibility

    static func anyVisible(_ states: [NSWindow.OcclusionState]) -> Bool {
        states.contains { $0.contains(.visible) }
    }

    private func updateVisibility() {
        let visible = windows.isEmpty || Self.anyVisible(windows.values.map(\.occlusionState))
        guard visible != isAnyVisible else { return }
        isAnyVisible = visible
        Log.engine.info("Surfaces \(visible ? "visible" : "hidden", privacy: .public)")
        onVisibilityChange?(visible)
    }

    func reassertOrdering() {
        for window in windows.values { window.show() }
    }
}
