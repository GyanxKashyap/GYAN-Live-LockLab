import Foundation
import Observation

/// Key-value backing for ConfigurationManager. UserDefaults in the app,
/// an in-memory dictionary in tests.
protocol SettingsStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
}

extension UserDefaults: SettingsStore {
    func set(_ data: Data?, forKey key: String) {
        if let data {
            set(data as Any, forKey: key)
        } else {
            removeObject(forKey: key)
        }
    }
}

final class InMemorySettingsStore: SettingsStore {
    private var storage: [String: Data] = [:]
    func data(forKey key: String) -> Data? { storage[key] }
    func set(_ data: Data?, forKey key: String) { storage[key] = data }
}

/// Single owner of persisted state. Views bind to `configuration`; anything
/// that must react to a change subscribes with `onChange`.
/// Every write goes straight to the store, so there is nothing to flush on quit.
@Observable
final class ConfigurationManager {
    private enum Key {
        static let configuration = "configuration"
        static let wallpaperBookmark = "wallpaperBookmark"
        static let importedWallpaper = "importedWallpaper"
        static let overrideDisplays = "overrideDisplays"
        static let isPaused = "isPaused"
    }

    var configuration: AppConfiguration {
        didSet {
            guard configuration != oldValue else { return }
            save()
            Log.config.info("Configuration changed")
            onChange?(configuration)
        }
    }

    @ObservationIgnored var onChange: ((AppConfiguration) -> Void)?
    @ObservationIgnored private let store: SettingsStore

    init(store: SettingsStore = UserDefaults.standard, arguments: [String] = CommandLine.arguments) {
        self.store = store
        var loaded = Self.load(from: store)
        // Development aid: `--performance quality|balanced|batterySaver` overrides
        // the saved mode for this run only (not saved, since didSet does not run in init).
        if let index = arguments.firstIndex(of: "--performance"),
           arguments.indices.contains(index + 1),
           let mode = PerformanceMode(rawValue: arguments[index + 1]) {
            loaded.performanceMode = mode
        }
        configuration = loaded
    }

    // MARK: Wallpaper (per slot)

    private static func bookmarkKey(_ slot: WallpaperSlot) -> String {
        slot == .all ? Key.wallpaperBookmark : "wallpaper.\(slot.key).bookmark"
    }
    private static func importedKey(_ slot: WallpaperSlot) -> String {
        slot == .all ? Key.importedWallpaper : "wallpaper.\(slot.key).imported"
    }

    /// Bookmark of the wallpaper for `slot`, or nil when none is set.
    func wallpaperBookmark(for slot: WallpaperSlot) -> Data? {
        store.data(forKey: Self.bookmarkKey(slot))
    }
    func setWallpaperBookmark(_ data: Data?, for slot: WallpaperSlot) {
        store.set(data, forKey: Self.bookmarkKey(slot))
        rememberSlot(slot, present: data != nil || importedWallpaperName(for: slot) != nil)
    }

    /// File name of a copy kept in the app container for `slot`.
    func importedWallpaperName(for slot: WallpaperSlot) -> String? {
        store.data(forKey: Self.importedKey(slot)).flatMap { String(data: $0, encoding: .utf8) }
    }
    func setImportedWallpaperName(_ name: String?, for slot: WallpaperSlot) {
        store.set(name.map { Data($0.utf8) }, forKey: Self.importedKey(slot))
        rememberSlot(slot, present: name != nil || wallpaperBookmark(for: slot) != nil)
    }

    /// Display UUIDs that have an override saved, so restore knows what to look for.
    var overrideDisplayUUIDs: [String] {
        get {
            guard let data = store.data(forKey: Key.overrideDisplays),
                  let list = try? JSONDecoder().decode([String].self, from: data) else { return [] }
            return list
        }
        set { store.set(try? JSONEncoder().encode(newValue), forKey: Key.overrideDisplays) }
    }

    private func rememberSlot(_ slot: WallpaperSlot, present: Bool) {
        guard case .display(let uuid) = slot else { return }
        var list = overrideDisplayUUIDs
        if present, !list.contains(uuid) { list.append(uuid) }
        if !present { list.removeAll { $0 == uuid } }
        overrideDisplayUUIDs = list
    }

    /// The user's last play/pause choice, restored on launch.
    var isPaused: Bool {
        get { store.data(forKey: Key.isPaused) == Data([1]) }
        set { store.set(newValue ? Data([1]) : nil, forKey: Key.isPaused) }
    }

    // MARK: Settings

    private func save() {
        do {
            store.set(try JSONEncoder().encode(configuration), forKey: Key.configuration)
        } catch {
            Log.config.error("Configuration could not be saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func load(from store: SettingsStore) -> AppConfiguration {
        guard let data = store.data(forKey: Key.configuration) else {
            return AppConfiguration()
        }
        do {
            return try JSONDecoder().decode(AppConfiguration.self, from: data)
        } catch {
            // Corrupt or from an incompatible version: fall back rather than crash.
            Log.config.error("Stored configuration unreadable, using defaults: \(error.localizedDescription, privacy: .public)")
            return AppConfiguration()
        }
    }
}
