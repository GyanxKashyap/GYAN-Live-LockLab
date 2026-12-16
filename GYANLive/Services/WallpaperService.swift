import Foundation

/// The one place that turns a user choice into engine activity and state updates,
/// and the only writer of wallpaper persistence. Works per slot: the default
/// wallpaper for all displays, or an override for one display.
final class WallpaperService {
    private let engine: WallpaperEngine
    private let state: AppState
    private let configuration: ConfigurationManager
    private let performance: PerformanceManager
    private let store: WallpaperStore
    private let makeBookmark: @MainActor (URL) throws -> Data
    private var loadTasks: [WallpaperSlot: Task<Void, Never>] = [:]
    private var persistenceTasks: [WallpaperSlot: Task<Void, Never>] = [:]
    private var persistenceIDs: [WallpaperSlot: UUID] = [:]
    /// Keeps sandbox access to each displayed file alive.
    private var access: [WallpaperSlot: SecurityScopedAccess] = [:]
    /// Playback state per video slot, aggregated into `state.playback` for the menu.
    private var playbackBySlot: [WallpaperSlot: PlaybackState] = [:]

    init(engine: WallpaperEngine, state: AppState, configuration: ConfigurationManager,
         performance: PerformanceManager, store: WallpaperStore = WallpaperStore(),
         makeBookmark: @escaping @MainActor (URL) throws -> Data = BookmarkService.makeBookmark) {
        self.engine = engine
        self.state = state
        self.configuration = configuration
        self.performance = performance
        self.store = store
        self.makeBookmark = makeBookmark
    }

    // MARK: User actions

    func chooseWallpaper(for slot: WallpaperSlot = .all) {
        guard let url = FilePickerService.pickWallpaper() else { return }
        chooseWallpaper(url: url, for: slot)
    }

    /// The same selection path for the file picker and integration tests.
    func chooseWallpaper(url: URL, for slot: WallpaperSlot = .all) {
        guard let wallpaper = Wallpaper(url: url) else {
            state.problem = "Unsupported file type"
            return
        }
        if slot == .all { setUserPaused(false) }
        remember(url: url, slot: slot)
        apply(wallpaper, slot: slot, access: SecurityScopedAccess(url: url))
    }

    func pause() { setUserPaused(true) }
    func resume() { setUserPaused(false) }

    private func setUserPaused(_ paused: Bool) {
        configuration.isPaused = paused
        state.userPaused = paused
        performance.update { $0.userPaused = paused }
    }

    /// Remove the default wallpaper and every override.
    func remove() {
        for task in persistenceTasks.values { task.cancel() }
        persistenceTasks.removeAll()
        persistenceIDs.removeAll()
        for slot in loadTasks.keys { loadTasks[slot]?.cancel() }
        loadTasks.removeAll()
        engine.stop()
        access.removeAll()
        configuration.setWallpaperBookmark(nil, for: .all)
        configuration.setImportedWallpaperName(nil, for: .all)
        for uuid in configuration.overrideDisplayUUIDs {
            configuration.setWallpaperBookmark(nil, for: .display(uuid: uuid))
            configuration.setImportedWallpaperName(nil, for: .display(uuid: uuid))
        }
        store.removeAll()
        setUserPaused(false)
        state.wallpaper = nil
        state.overrides = [:]
        playbackBySlot.removeAll()
        state.playback = .idle
        state.problem = nil
        Log.engine.info("All wallpapers removed")
    }

    /// Remove one display's override; it falls back to the default.
    func removeOverride(for uuid: String) {
        let slot = WallpaperSlot.display(uuid: uuid)
        persistenceTasks[slot]?.cancel()
        persistenceTasks[slot] = nil
        persistenceIDs[slot] = nil
        loadTasks[slot]?.cancel()
        loadTasks[slot] = nil
        engine.clear(slot)
        access[slot] = nil
        configuration.setWallpaperBookmark(nil, for: slot)
        configuration.setImportedWallpaperName(nil, for: slot)
        store.remove(slot)
        state.overrides[uuid] = nil
        setPlayback(.idle, for: slot)
        Log.engine.info("Override removed for display")
    }

    // MARK: Persistence

    private func remember(url: URL, slot: WallpaperSlot) {
        persistenceTasks[slot]?.cancel()
        persistenceTasks[slot] = nil
        persistenceIDs[slot] = nil
        configuration.setImportedWallpaperName(nil, for: slot)
        store.remove(slot)
        if saveBookmark(for: url, slot: slot) { return }

        Log.config.info("Falling back to an imported copy for \(slot.key, privacy: .public)")
        let access = SecurityScopedAccess(url: url)
        let id = UUID()
        persistenceIDs[slot] = id
        persistenceTasks[slot] = Task { [weak self, store] in
            defer {
                withExtendedLifetime(access) {}
                if self?.persistenceIDs[slot] == id {
                    self?.persistenceTasks[slot] = nil
                    self?.persistenceIDs[slot] = nil
                }
            }
            do {
                try Task.checkCancellation()
                let copy = try await store.importCopy(of: url, slot: slot)
                guard !Task.isCancelled, self?.persistenceIDs[slot] == id else { return }
                self?.configuration.setImportedWallpaperName(copy.lastPathComponent, for: slot)
            } catch is CancellationError {
                // A newer selection or Remove superseded this import.
            } catch {
                guard !Task.isCancelled, self?.persistenceIDs[slot] == id else { return }
                self?.state.problem = "Couldn't save wallpaper for next launch"
                Log.config.error("Import failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    @discardableResult
    private func saveBookmark(for url: URL, slot: WallpaperSlot) -> Bool {
        do {
            configuration.setWallpaperBookmark(try makeBookmark(url), for: slot)
            Log.config.info("Bookmark saved for \(slot.key, privacy: .public)")
            return true
        } catch let error as NSError {
            configuration.setWallpaperBookmark(nil, for: slot)
            Log.config.error("Bookmark could not be created: \(error.domain, privacy: .public) \(error.code) \(error.userInfo[NSDebugDescriptionErrorKey] as? String ?? "", privacy: .public)")
            return false
        }
    }

    // MARK: Launch

    /// Development aid: `GYANLive --wallpaper /path/to/file [--save-bookmark]`.
    func applyLaunchArgumentWallpaper(_ arguments: [String] = CommandLine.arguments) -> Bool {
        guard let index = arguments.firstIndex(of: "--wallpaper"),
              arguments.indices.contains(index + 1) else { return false }
        let url = URL(fileURLWithPath: arguments[index + 1])
        guard let wallpaper = Wallpaper(url: url) else {
            Log.config.error("--wallpaper argument is not a supported file")
            return false
        }
        Log.config.info("Applying wallpaper from launch argument")
        if arguments.contains("--save-bookmark") {
            remember(url: url, slot: .all)
        }
        apply(wallpaper, slot: .all, access: SecurityScopedAccess(url: url))
        return true
    }

    /// Bring back everything saved by a previous run.
    func restoreSavedWallpapers() {
        setUserPaused(configuration.isPaused)
        restore(slot: .all)
        for uuid in configuration.overrideDisplayUUIDs {
            restore(slot: .display(uuid: uuid))
        }
    }

    private func restore(slot: WallpaperSlot) {
        if let name = configuration.importedWallpaperName(for: slot) {
            if let url = store.importedURL(named: name, slot: slot), let wallpaper = Wallpaper(url: url) {
                Log.config.info("Restoring imported wallpaper for \(slot.key, privacy: .public)")
                apply(wallpaper, slot: slot, access: SecurityScopedAccess(url: url))
            } else {
                reportMissing(slot)
            }
            return
        }
        guard let bookmark = configuration.wallpaperBookmark(for: slot) else {
            if slot == .all { Log.config.info("No saved wallpaper") }
            return
        }
        let resolved: BookmarkService.Resolved
        do {
            resolved = try BookmarkService.resolve(bookmark)
        } catch {
            Log.config.error("Bookmark for \(slot.key, privacy: .public) could not be resolved: \(error.localizedDescription, privacy: .public)")
            reportMissing(slot)
            return
        }
        let access = SecurityScopedAccess(url: resolved.url)
        if resolved.isStale {
            configuration.setWallpaperBookmark(try? BookmarkService.makeBookmark(for: resolved.url), for: slot)
            Log.config.info("Stale bookmark refreshed for \(slot.key, privacy: .public)")
        }
        guard FileManager.default.fileExists(atPath: resolved.url.path),
              let wallpaper = Wallpaper(url: resolved.url) else {
            reportMissing(slot)
            return
        }
        Log.config.info("Restoring saved wallpaper for \(slot.key, privacy: .public)")
        apply(wallpaper, slot: slot, access: access)
    }

    private func reportMissing(_ slot: WallpaperSlot) {
        state.problem = slot == .all ? "Saved wallpaper file is missing" : "A display's saved wallpaper is missing"
        Log.config.error("Saved wallpaper missing for \(slot.key, privacy: .public)")
    }

    // MARK: Apply

    private func apply(_ wallpaper: Wallpaper, slot: WallpaperSlot, access: SecurityScopedAccess) {
        loadTasks[slot]?.cancel()
        self.access[slot] = access
        state.problem = nil

        switch wallpaper {
        case .image(let url):
            guard let renderer = ImageRenderer(url: url) else {
                fail(wallpaper, "Couldn't load \(wallpaper.displayName)")
                return
            }
            setPlayback(.idle, for: slot)
            start(renderer, wallpaper: wallpaper, slot: slot)

        case .video(let url):
            let renderer = VideoRenderer()
            renderer.apply(maxPixelSize: engine.maxPixelSize)
            renderer.onStateChange = { [weak self] playback in
                self?.setPlayback(playback, for: slot)
                if case .failed(let message) = playback { self?.state.problem = message }
            }
            loadTasks[slot] = Task { [weak self] in
                do {
                    try await renderer.load(url: url)
                    guard !Task.isCancelled else { return }
                    self?.start(renderer, wallpaper: wallpaper, slot: slot)
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.fail(wallpaper, "Couldn't play \(wallpaper.displayName)")
                }
            }
        }
    }

    private func start(_ renderer: WallpaperRenderer, wallpaper: Wallpaper, slot: WallpaperSlot) {
        engine.set(renderer, for: slot)
        performance.reapply()
        switch slot {
        case .all: state.wallpaper = wallpaper
        case .display(let uuid): state.overrides[uuid] = wallpaper
        }
        Log.engine.info("Wallpaper applied for \(slot.key, privacy: .public): \(wallpaper.displayName, privacy: .private)")
    }

    private func setPlayback(_ playback: PlaybackState, for slot: WallpaperSlot) {
        if playback == .idle { playbackBySlot[slot] = nil } else { playbackBySlot[slot] = playback }
        state.playback = PlaybackState.aggregate(Array(playbackBySlot.values))
    }

    private func fail(_ wallpaper: Wallpaper, _ message: String) {
        state.problem = message
        Log.engine.error("Wallpaper failed: \(wallpaper.url.lastPathComponent, privacy: .private) — \(message, privacy: .public)")
    }
}
