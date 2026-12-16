import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    let configuration = ConfigurationManager()
    let displayManager = DisplayManager()
    private(set) lazy var engine = WallpaperEngine(displays: displayManager)
    private(set) lazy var performance = PerformanceManager(configuration: configuration.configuration)
    private var systemMonitor: SystemMonitor?
    private(set) lazy var wallpaperService = WallpaperService(
        engine: engine, state: state, configuration: configuration, performance: performance
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.app.info("LockLab launched")

        // No login-item registration in this experiment.
        configuration.onChange = { [weak self] config in
            self?.performance.update(configuration: config)
            self?.engine.apply(config.scaling)
        }
        engine.apply(configuration.configuration.scaling)

        // Performance decision -> engine and menu.
        performance.onStateChange = { [weak self] state in
            guard let self else { return }
            switch state {
            case .active(let quality):
                self.engine.apply(quality)
                self.engine.resume()
                self.state.suspendReason = nil
            case .suspended(let reason):
                self.engine.pause()
                self.state.suspendReason = reason
            }
        }

        // Visibility and system events -> performance signals.
        engine.onVisibilityChange = { [weak self] visible in
            self?.performance.update { $0.allSurfacesHidden = !visible }
        }
        let monitor = SystemMonitor(performance: performance)
        monitor.onWake = { [weak self] in self?.engine.reassertOrdering() }
        systemMonitor = monitor

        // Displays for the Settings UI.
        state.displays = displayManager.displays
        let previousOnChange = displayManager.onChange
        displayManager.onChange = { [weak self] change in
            previousOnChange?(change)
            self?.state.displays = self?.displayManager.displays ?? []
        }

        // Never restore a desktop window over the user's existing wallpaper.
        showSetup(lockVideo)
    }

    let lockVideo = LockVideo()
    private var setup: NSWindow?
    func showSetup(_ video: LockVideo) {
        if setup == nil {
            let view = LockSetup(video: video, state: state, configuration: configuration)
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "GYAN Live LockLab"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            setup = window
        }
        NSApp.activate()
        setup?.makeKeyAndOrderFront(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine.stop()
        Log.app.info("LockLab terminating")
    }
}
