import SwiftUI

@main
struct GYANLiveApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private var menuIcon: String {
        appDelegate.state.playback == .playing ? "lock.rectangle.stack.fill" : "lock.rectangle.stack"
    }

    private var accessibilityLabel: String {
        let state = appDelegate.state
        guard state.hasAnyWallpaper else { return "GYAN LockLab, no wallpaper" }
        let status = state.suspendReason?.title ?? "playing"
        return "GYAN LockLab, \(state.title), \(status)"
    }

    var body: some Scene {
        MenuBarExtra {
            Text("GYAN Live LockLab · Experimental")
            Button("Lock Screen Setup…") { appDelegate.showSetup(appDelegate.lockVideo) }
            Divider()
            MenuBarView(state: appDelegate.state, service: appDelegate.wallpaperService,
                        configuration: appDelegate.configuration)
        } label: {
            Image(systemName: menuIcon)
                .accessibilityLabel(accessibilityLabel)
        }

        Settings {
            SettingsView(configuration: appDelegate.configuration,
                         state: appDelegate.state, service: appDelegate.wallpaperService)
        }
    }
}
