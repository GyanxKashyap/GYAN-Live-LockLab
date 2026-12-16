import AppKit

/// What changed between two display snapshots.
struct DisplayChange: Equatable, Sendable {
    var added: [Display] = []
    var removed: [Display] = []
    /// Same ID, different frame or scale.
    var updated: [Display] = []

    var isEmpty: Bool { added.isEmpty && removed.isEmpty && updated.isEmpty }
}

/// What the engine needs from a display provider. DisplayManager is the real
/// one; tests use a fake.
protocol DisplaySource: AnyObject {
    var displays: [Display] { get }
    var onChange: ((DisplayChange) -> Void)? { get set }
}

/// Discovers connected displays and reports changes.
final class DisplayManager: DisplaySource {
    private(set) var displays: [Display] = []

    /// Called on the main actor after `displays` has been updated.
    var onChange: ((DisplayChange) -> Void)?

    // Only written in init and read in deinit, so no concurrent access is possible.
    // `deinit` is nonisolated in Swift 6, hence the explicit opt-out.
    nonisolated(unsafe) private var observer: NSObjectProtocol?
    private var pendingRefresh: Task<Void, Never>?

    /// Plugging in a monitor fires the notification several times as the system
    /// settles resolution, arrangement and colour profile. Coalescing avoids
    /// tearing down and rebuilding surfaces for every intermediate state.
    private let settleDelay: Duration = .milliseconds(300)

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleRefresh()
            }
        }
        Log.display.debug("Subscribed to screen parameter changes")
        refresh()
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func scheduleRefresh() {
        pendingRefresh?.cancel()
        pendingRefresh = Task { [weak self, settleDelay] in
            try? await Task.sleep(for: settleDelay)
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    /// Re-read NSScreen.screens, diff against `displays`, store the new list, and
    /// notify `onChange` if anything changed.
    func refresh() {
        var current: [Display] = []
        for screen in NSScreen.screens {
            if let display = Display(screen: screen) {
                current.append(display)
            } else {
                Log.display.error("Screen without a display ID was skipped: \(screen.localizedName, privacy: .public)")
            }
        }

        let change = Self.diff(old: displays, new: current)
        displays = current

        guard !change.isEmpty else { return }
        Log.display.info(
            "Displays changed: +\(change.added.count) -\(change.removed.count) ~\(change.updated.count), total \(current.count)"
        )
        onChange?(change)
    }

    /// Pure function so it can be unit-tested without AppKit screens.
    static func diff(old: [Display], new: [Display]) -> DisplayChange {
        var remaining = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) })
        var change = DisplayChange()

        for display in new {
            if let previous = remaining.removeValue(forKey: display.id) {
                if previous != display {
                    change.updated.append(display)
                }
            } else {
                change.added.append(display)
            }
        }

        // Anything still in the dictionary was not seen in `new`.
        // Keep `old` order so results are deterministic for tests.
        change.removed = old.filter { remaining[$0.id] != nil }
        return change
    }
}
