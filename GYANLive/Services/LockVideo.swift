import AppKit
import AVFoundation
import Observation
import UniformTypeIdentifiers

/// LockLab and the system-hosted extension run in separate sandboxes.
/// Only the host can replace this user's one private copy.
struct LockVideoStore: Sendable {
    let root: URL
    init(root: URL = URL(fileURLWithPath: "/Users/Shared/GYANLiveLockLab", isDirectory: true)) {
        self.root = root
    }

    var folder: URL { root.appendingPathComponent(String(getuid()), isDirectory: true) }
    var config: URL { folder.appendingPathComponent("config.json") }
    struct Selection: Codable, Sendable {
        var schemaVersion = 1
        let assetID: UUID
        let videoFileName: String
        let gravity: String
        var isMuted = true
    }

    private func prepare(_ path: URL) throws {
        if mkdir(path.path, 0o700) != 0 && errno != EEXIST { throw CocoaError(.fileWriteNoPermission) }
        var status = stat()
        guard lstat(path.path, &status) == 0, status.st_uid == getuid(),
              status.st_mode & S_IFMT == S_IFDIR, status.st_mode & 0o077 == 0,
              path.standardizedFileURL.path == path.resolvingSymlinksInPath().path else {
            throw CocoaError(.fileWriteNoPermission)
        }
    }

    func current() -> URL? {
        guard let bytes = try? Data(contentsOf: config),
              let s = try? JSONDecoder().decode(Selection.self, from: bytes),
              ["mov","mp4","m4v"].contains((s.videoFileName as NSString).pathExtension),
              (s.videoFileName as NSString).deletingPathExtension == s.assetID.uuidString else { return nil }
        return folder.appendingPathComponent(s.videoFileName)
    }

    func save(_ source: URL, gravity: String) async throws {
        let ext = source.pathExtension.lowercased()
        guard ["mov","mp4","m4v"].contains(ext), source.isFileURL,
              try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        let asset = AVURLAsset(url: source)
        guard try await asset.load(.isPlayable),
              try await !asset.loadTracks(withMediaType: .video).isEmpty,
              try await asset.load(.duration).seconds > 0 else { throw CocoaError(.fileReadCorruptFile) }
        try prepare(root)
        try prepare(folder)
        let previous = current()
        let id = UUID()
        let name = id.uuidString + "." + ext
        let target = folder.appendingPathComponent(name)
        let manifest = Selection(assetID: id, videoFileName: name, gravity: gravity)
        let bytes = try JSONEncoder().encode(manifest)
        try await Task.detached(priority: .userInitiated) {
            // Copy just the data, excluding the original's ACLs and metadata.
            guard copyfile(source.path, target.path, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_EXCL)) == 0
            else { throw CocoaError(.fileWriteUnknown) }
            guard chmod(target.path, 0o600) == 0 else {
                try? FileManager.default.removeItem(at: target)
                throw CocoaError(.fileWriteNoPermission)
            }
        }.value
        let pending = folder.appendingPathComponent(id.uuidString + ".json")
        do {
            try Task.checkCancellation()
            try bytes.write(to: pending, options: .withoutOverwriting)
            guard chmod(pending.path, 0o600) == 0, rename(pending.path, config.path) == 0 else {
                throw CocoaError(.fileWriteNoPermission)
            }
        } catch {
            try? FileManager.default.removeItem(at: pending)
            try? FileManager.default.removeItem(at: target)
            throw error
        }
        if let previous { try? FileManager.default.removeItem(at: previous) }
    }

    func reset() throws {
        try prepare(root)
        try prepare(folder)
        let previous = current()
        if FileManager.default.fileExists(atPath: config.path) { try FileManager.default.removeItem(at: config) }
        if let previous, FileManager.default.fileExists(atPath: previous.path) {
            try FileManager.default.removeItem(at: previous)
        }
    }
}

@Observable
final class LockVideo {
    private let store = LockVideoStore()
    var poster: NSImage?
    private(set) var selectedURL: URL?
    private(set) var busy = false
    private(set) var message: String?
    private(set) var custom = false

    init() { selectedURL = store.current(); custom = selectedURL != nil }

    func pick(gravity: ScalingMode) {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, .init(filenameExtension: "m4v") ?? .movie]
        panel.message = "Choose a video visible to anyone looking at your locked Mac."
        panel.prompt = "Use for LockLab"
        panel.allowsMultipleSelection = false
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        save(url, gravity: gravity)
    }

    func save(_ url: URL, gravity: ScalingMode) {
        guard !busy else { return }
        busy = true
        message = nil
        let access = SecurityScopedAccess(url: url)
        Task {
            defer { withExtendedLifetime(access) {}; busy = false }
            do {
                try await store.save(url, gravity: gravity.rawValue)
                selectedURL = store.current()
                custom = true
                message = "Video ready. Select GYAN LockLab in Wallpaper settings again to refresh."
            } catch {
                message = "Couldn’t save this video. Try a local MP4 or MOV. " + error.localizedDescription
            }
        }
    }

    func reset() {
        guard !busy else { return }
        do {
            try store.reset()
            selectedURL = nil
            custom = false
            message = "Demo restored. Reselect GYAN LockLab in Wallpaper settings to refresh."
        } catch { message = error.localizedDescription }
    }

    func openWallpaper() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
