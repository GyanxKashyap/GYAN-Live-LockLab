import AppKit

/// A connected display, snapshotted from `NSScreen`.
/// Value type so `DisplayManager` can diff old vs. new sets cheaply.
struct Display: Identifiable, Hashable, Sendable {
    /// Core Graphics display ID. Stable while the display stays connected,
    /// but can change across reboots and reconnects.
    let id: CGDirectDisplayID
    /// Stable identity across reboots; the key for per-display wallpapers.
    let uuid: String
    /// Human-readable name for Settings ("Built-in Retina Display", "DELL U2723QE").
    let name: String
    /// Full bounds in global screen coordinates (points), including menu bar and Dock area.
    let frame: CGRect
    /// Backing scale factor (2.0 on Retina).
    let scale: CGFloat

    init(id: CGDirectDisplayID, frame: CGRect, scale: CGFloat, uuid: String? = nil, name: String = "Display") {
        self.id = id
        self.uuid = uuid ?? "display-\(id)"
        self.name = name
        self.frame = frame
        self.scale = scale
    }

    /// Returns nil if the screen has no display ID, which should not happen for real hardware.
    init?(screen: NSScreen) {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
        let id = number.uint32Value
        let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue()
        let uuidString = uuid.map { CFUUIDCreateString(nil, $0) as String }
        self.init(id: id, frame: screen.frame, scale: screen.backingScaleFactor,
                  uuid: uuidString, name: screen.localizedName)
    }
}
