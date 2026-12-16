import SwiftUI

/// Contents of the status-bar menu.
struct MenuBarView: View {
    let state: AppState
    let service: WallpaperService
    @Bindable var configuration: ConfigurationManager
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text(state.title)
        if !state.hasAnyWallpaper {
            Text("Choose a video or image to begin")
        }
        if let problem = state.problem {
            Text(problem)
        } else if let reason = state.suspendReason, reason != .userPaused, state.hasAnyWallpaper {
            Text(reason.title)
        }
        Divider()

        if state.playback == .loading {
            Text("Loading…")
        } else if state.hasAnyWallpaper, state.playback != .idle {
            if state.userPaused {
                Button("Resume") { service.resume() }
            } else {
                Button("Pause") { service.pause() }
            }
        }

        Button(state.wallpaper == nil ? "Choose Lab Desktop…" : "Change Lab Desktop…") {
            service.chooseWallpaper()
        }
        Button(state.overrides.isEmpty ? "Remove Wallpaper" : "Remove All Wallpapers") { service.remove() }
            .disabled(!state.hasAnyWallpaper)
        Divider()

        Button("Settings…") {
            // Agent apps have no key window to anchor the Settings scene; activating
            // first brings the window in front of whatever the user was using.
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")
        Divider()

        Button("Quit GYAN Live LockLab") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }
}
