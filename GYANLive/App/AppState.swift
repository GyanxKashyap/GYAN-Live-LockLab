import Observation

/// Observable state shared by WallpaperService and the app lifecycle wiring.
@Observable
final class AppState {
    /// The default wallpaper (slot `.all`).
    var wallpaper: Wallpaper?
    /// Per-display overrides by display UUID.
    var overrides: [String: Wallpaper] = [:]
    /// Connected displays, for the Settings UI.
    var displays: [Display] = []

    var hasAnyWallpaper: Bool { wallpaper != nil || !overrides.isEmpty }

    /// Menu title: the default wallpaper's name, or a summary of per-display choices.
    var title: String {
        if let wallpaper { return wallpaper.displayName }
        switch overrides.count {
        case 0: return "No wallpaper yet"
        case 1: return overrides.values.first?.displayName ?? "No wallpaper yet"
        default: return "\(overrides.count) per-display wallpapers"
        }
    }
    var playback: PlaybackState = .idle
    /// The user's own pause, as opposed to a system-driven suspension.
    var userPaused = false
    /// Why rendering is suspended, if it is.
    var suspendReason: SuspendReason?
    /// Short, user-facing problem description. Nil when everything is fine.
    var problem: String?
    /// Set when macOS wants the login item approved in System Settings.
    var loginItemNeedsApproval = false
}
