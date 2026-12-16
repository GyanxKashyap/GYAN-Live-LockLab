import AppKit

/// One borderless window per display, placed at the desktop window level so it
/// sits above the system wallpaper and below Finder's desktop icons.
///
/// Everything that makes this window behave like a wallpaper instead of an app
/// window is set in `configure()`. Read the comments there.
final class WallpaperWindow: NSWindow {
    private(set) var display: Display

    init(display: Display, contentView: NSView) {
        self.display = display
        super.init(
            contentRect: display.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.contentView = contentView
        configure()
    }

    // A wallpaper must never take keyboard focus or become the "main" window.
    // Overriding these is the only reliable way; the property setters are not enough.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Called by the engine when the display's geometry changes (resolution, arrangement).
    func update(to display: Display) {
        self.display = display
        setFrame(display.frame, display: true)
    }

    /// Show without activating the app or stealing focus from whatever is frontmost.
    func show() {
        orderFrontRegardless()
    }

    private func configure() {
        // WindowServer stacks windows by level. kCGDesktopWindowLevel is where the
        // system draws the wallpaper; kCGDesktopIconWindowLevel (higher) is where
        // Finder draws icons and macOS 14+ draws widgets. Sitting at desktop level
        // puts us between the two.
        // VERIFY (Phase 2): if the system wallpaper covers us on this macOS version,
        // try desktop level + 1.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))

        // .canJoinAllSpaces  -> one window shows on every Space, no per-Space copies.
        // .stationary        -> unaffected by Mission Control / Exposé, exactly like
        //                       the desktop itself.
        // .ignoresCycle      -> excluded from Cmd-` window cycling.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        // Clicks pass straight through to Finder's icon window below us.
        ignoresMouseEvents = true

        // Cosmetics and hygiene.
        hasShadow = false
        isOpaque = true
        backgroundColor = .black
        animationBehavior = .none          // no zoom/fade when ordering in or out
        isExcludedFromWindowsMenu = true
        isMovable = false
        isRestorable = false
        hidesOnDeactivate = false          // stay visible when our app is not frontmost
        isReleasedWhenClosed = false       // ARC owns the window, not close()
    }
}
