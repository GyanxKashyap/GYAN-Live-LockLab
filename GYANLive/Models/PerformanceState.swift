/// Everything the performance decision depends on. Updated by SystemMonitor,
/// the engine (visibility) and the user (pause).
struct SystemSignals: Equatable, Sendable {
    var userPaused = false
    var systemAsleep = false
    var displaysAsleep = false
    var sessionInactive = false     // fast user switching: another user is at the keyboard
    var allSurfacesHidden = false   // every wallpaper window fully covered
    var onBattery = false
    var lowPowerMode = false
    var reduceMotion = false
}

enum SuspendReason: String, Equatable, Sendable {
    case userPaused
    case systemSleep
    case displaySleep
    case sessionInactive
    case hidden
    case battery
    case reduceMotion

    /// Short text for the menu.
    var title: String {
        switch self {
        case .userPaused: "Paused"
        case .systemSleep: "Paused: system asleep"
        case .displaySleep: "Paused: display asleep"
        case .sessionInactive: "Paused: another user is active"
        case .hidden: "Paused: wallpaper hidden"
        case .battery: "Paused: on battery"
        case .reduceMotion: "Paused: Reduce Motion is on"
        }
    }
}

enum PerformanceState: Equatable, Sendable {
    case active(RenderQuality)
    case suspended(SuspendReason)

    var isActive: Bool {
        if case .active = self { return true }
        return false
    }
}
