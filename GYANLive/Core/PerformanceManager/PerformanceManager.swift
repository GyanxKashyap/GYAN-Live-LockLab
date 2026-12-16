import Foundation

/// Turns system signals and the user's configuration into a single rendering
/// decision. The reducer is pure and fully unit-tested; the class around it just
/// holds the latest inputs and notifies when the decision changes.
final class PerformanceManager {
    private(set) var signals = SystemSignals()
    private(set) var configuration: AppConfiguration
    private(set) var state: PerformanceState

    /// Called whenever `state` changes, and on `reapply()`.
    var onStateChange: ((PerformanceState) -> Void)?

    init(configuration: AppConfiguration) {
        self.configuration = configuration
        state = Self.resolve(signals: SystemSignals(), configuration: configuration)
    }

    func update(_ change: (inout SystemSignals) -> Void) {
        var next = signals
        change(&next)
        guard next != signals else { return }
        signals = next
        recompute()
    }

    func update(configuration: AppConfiguration) {
        guard configuration != self.configuration else { return }
        self.configuration = configuration
        recompute()
    }

    /// Push the current decision again, e.g. after a new renderer started.
    func reapply() {
        onStateChange?(state)
    }

    private func recompute() {
        let next = Self.resolve(signals: signals, configuration: configuration)
        guard next != state else { return }
        state = next
        Log.performance.info("Performance state: \(String(describing: next), privacy: .public)")
        onStateChange?(next)
    }

    /// Priority order matters: the most fundamental reasons win so the menu shows
    /// the one the user can least do anything about first.
    static func resolve(signals s: SystemSignals, configuration c: AppConfiguration) -> PerformanceState {
        if s.systemAsleep { return .suspended(.systemSleep) }
        if s.displaysAsleep { return .suspended(.displaySleep) }
        if s.sessionInactive { return .suspended(.sessionInactive) }
        if s.userPaused { return .suspended(.userPaused) }
        if s.allSurfacesHidden { return .suspended(.hidden) }
        if s.onBattery && c.pauseOnBattery { return .suspended(.battery) }
        if s.reduceMotion { return .suspended(.reduceMotion) }

        let reduced = c.performanceMode == .batterySaver || s.lowPowerMode
        return .active(reduced ? .reduced : .full)
    }
}
