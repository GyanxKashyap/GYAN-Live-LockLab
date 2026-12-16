import AppKit
import IOKit.ps

/// Watches the system events that should change rendering and pushes them into
/// PerformanceManager. All observers land on the main actor.
final class SystemMonitor {
    private let performance: PerformanceManager
    private var tokens: [NSObjectProtocol] = []
    private var powerSource: CFRunLoopSource?
    /// Fired on wake so the engine can re-assert window ordering.
    var onWake: (() -> Void)?

    init(performance: PerformanceManager) {
        self.performance = performance
        observeWorkspace()
        observePowerState()
        observePowerSource()
        observeAccessibility()
        readInitialState()
    }

    deinit {
        // Tokens and run-loop source are only touched here after init; safe.
        MainActor.assumeIsolated {
            let center = NSWorkspace.shared.notificationCenter
            for token in tokens { center.removeObserver(token) }
            for token in tokens { NotificationCenter.default.removeObserver(token) }
            if let powerSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .defaultMode)
            }
        }
    }

    // MARK: Sleep, wake, session

    private func observeWorkspace() {
        let center = NSWorkspace.shared.notificationCenter
        func on(_ name: Notification.Name, _ handler: @escaping @MainActor () -> Void) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { handler() }
            }
            tokens.append(token)
        }
        on(NSWorkspace.willSleepNotification) { [weak self] in
            self?.performance.update { $0.systemAsleep = true }
        }
        on(NSWorkspace.didWakeNotification) { [weak self] in
            self?.performance.update { $0.systemAsleep = false }
            self?.onWake?()
        }
        on(NSWorkspace.screensDidSleepNotification) { [weak self] in
            self?.performance.update { $0.displaysAsleep = true }
        }
        on(NSWorkspace.screensDidWakeNotification) { [weak self] in
            self?.performance.update { $0.displaysAsleep = false }
            self?.onWake?()
        }
        on(NSWorkspace.sessionDidResignActiveNotification) { [weak self] in
            self?.performance.update { $0.sessionInactive = true }
        }
        on(NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] in
            self?.performance.update { $0.sessionInactive = false }
        }
    }

    // MARK: Low Power Mode

    private func observePowerState() {
        let token = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { [weak self] in
                self?.performance.update { $0.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled }
            }
        }
        tokens.append(token)
    }

    // MARK: Battery vs. mains (IOKit)

    private func observePowerSource() {
        // IOKit calls back with a C function pointer; smuggle `self` through the context.
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<SystemMonitor>.fromOpaque(context).takeUnretainedValue()
            // The source is scheduled on the main run loop, so this is the main thread.
            MainActor.assumeIsolated { monitor.readPowerSource() }
        }, context)?.takeRetainedValue() else {
            Log.performance.error("Power source notifications unavailable")
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        powerSource = source
    }

    private func readPowerSource() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        else { return }
        let onBattery = type == kIOPSBatteryPowerValue
        performance.update { $0.onBattery = onBattery }
    }

    // MARK: Reduce Motion

    private func observeAccessibility() {
        let token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { [weak self] in
                self?.performance.update { $0.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
            }
        }
        tokens.append(token)
    }

    private func readInitialState() {
        readPowerSource()
        performance.update {
            $0.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
            $0.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }
    }
}
