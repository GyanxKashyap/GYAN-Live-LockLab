import AppKit

/// How hard the renderer should work. Decided by PerformanceManager (Phase 9).
enum RenderQuality: Sendable {
    case full
    case reduced
}

/// Produces the content shown on each wallpaper surface.
/// Video, image, GIF and Metal renderers all conform to this. The engine never
/// knows which one it is holding.
protocol WallpaperRenderer: AnyObject {
    /// A fresh, layer-backed view sized for one display. Called once per surface.
    /// The engine owns the returned view's lifecycle; the renderer may keep a
    /// weak reference if it needs to update it later.
    func makeView(for display: Display) -> NSView

    func play()
    func pause()
    /// Release all resources. The renderer is not reused after this.
    func stop()

    /// Largest pixel size worth producing. Anything above this is wasted work,
    /// because no connected display can show it. Called before makeView and
    /// again whenever displays or performance mode change.
    func apply(maxPixelSize: CGSize)
    /// Update every live surface in place. Must not restart playback.
    func apply(_ scaling: ScalingMode)
}

extension ScalingMode {
    var layerGravity: CALayerContentsGravity {
        self == .fill ? .resizeAspectFill : .resizeAspect
    }
}
