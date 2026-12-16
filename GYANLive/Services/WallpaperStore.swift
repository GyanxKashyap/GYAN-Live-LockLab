import Foundation

/// Keeps private copies of wallpapers inside the app's container, one per slot.
/// Used when a security-scoped bookmark cannot be created, and robust against the
/// original being moved, deleted, or evicted to iCloud.
final class WallpaperStore {
    private let directory: URL
    private var imports: [WallpaperSlot: UUID] = [:]
    private let copyFile: @Sendable (URL, URL) async throws -> Void

    init(directory: URL? = nil,
         copyFile: @escaping @Sendable (URL, URL) async throws -> Void = { source, destination in
             try await Task.detached(priority: .userInitiated) {
                 try FileManager.default.copyItem(at: source, to: destination)
             }.value
         }) {
        self.copyFile = copyFile
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.directory = base.appendingPathComponent("GYANLiveLockLab/Wallpapers", isDirectory: true)
        }
    }

    private func slotDirectory(_ slot: WallpaperSlot) -> URL {
        directory.appendingPathComponent(slot.key, isDirectory: true)
    }

    /// Copies `source` into the slot, replacing any previous import there.
    func importCopy(of source: URL, slot: WallpaperSlot) async throws -> URL {
        let id = UUID()
        imports[slot] = id
        let dir = slotDirectory(slot)
        let destination = dir.appendingPathComponent(source.lastPathComponent)
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("gyanlive-import-\(id)", isDirectory: true)
        defer {
            try? fm.removeItem(at: staging)
            if imports[slot] == id { imports[slot] = nil }
        }
        try Task.checkCancellation()
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        try await copyFile(source, staging.appendingPathComponent(source.lastPathComponent))
        try Task.checkCancellation()
        guard imports[slot] == id else { throw CancellationError() }

        // Only the latest import may publish. Removal and this short commit run
        // on MainActor, so a background copy can never recreate a removed slot.
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        if fm.fileExists(atPath: dir.path) { try fm.removeItem(at: dir) }
        try fm.moveItem(at: staging, to: dir)
        Log.config.info("Wallpaper imported into container for \(slot.key, privacy: .public)")
        return destination
    }

    func importedURL(named name: String, slot: WallpaperSlot) -> URL? {
        let fm = FileManager.default
        let url = slotDirectory(slot).appendingPathComponent(name)
        if fm.fileExists(atPath: url.path) { return url }

        // 1.0.0 kept the single import directly in `directory`. Move it into the default slot.
        if slot == .all {
            let legacy = directory.appendingPathComponent(name)
            if fm.fileExists(atPath: legacy.path) {
                do {
                    try fm.createDirectory(at: slotDirectory(slot), withIntermediateDirectories: true)
                    try fm.moveItem(at: legacy, to: url)
                    Log.config.info("Migrated 1.0.0 wallpaper import into the default slot")
                    return url
                } catch {
                    Log.config.error("Could not migrate legacy import: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        return nil
    }

    func remove(_ slot: WallpaperSlot) {
        imports[slot] = nil
        try? FileManager.default.removeItem(at: slotDirectory(slot))
    }

    func removeAll() {
        imports.removeAll()
        try? FileManager.default.removeItem(at: directory)
    }
}
