import AppKit

/// Test renderer. Fills each surface with a colour derived from the display ID
/// so multiple displays are distinguishable.
final class SolidColorRenderer: WallpaperRenderer {
    func makeView(for display: Display) -> NSView {
        let view = NSView(frame: CGRect(origin: .zero, size: display.frame.size))
        view.wantsLayer = true
        view.layer?.backgroundColor = Self.color(for: display.id).cgColor
        return view
    }

    func play() {}
    func pause() {}
    func stop() {}
    func apply(maxPixelSize: CGSize) {}
    func apply(_ scaling: ScalingMode) {}

    private static func color(for id: CGDirectDisplayID) -> NSColor {
        let hue = CGFloat(id % 360) / 360
        return NSColor(hue: hue, saturation: 0.6, brightness: 0.55, alpha: 1)
    }
}
