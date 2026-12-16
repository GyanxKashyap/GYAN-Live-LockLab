/// Lifecycle of the current media, as reported by PlaybackManager.
enum PlaybackState: Equatable, Sendable {
    case idle
    case loading
    case playing
    case paused
    case failed(String)

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }

    /// One state for the menu when several renderers run (default plus per-display overrides).
    /// A failure or a load in progress is worth reporting over anything else; otherwise
    /// "playing" wins over "paused" so the icon reflects that something is moving.
    static func aggregate(_ states: [PlaybackState]) -> PlaybackState {
        if let failed = states.first(where: \.isFailed) { return failed }
        if states.contains(.loading) { return .loading }
        if states.contains(.playing) { return .playing }
        if states.contains(.paused) { return .paused }
        return .idle
    }
}
