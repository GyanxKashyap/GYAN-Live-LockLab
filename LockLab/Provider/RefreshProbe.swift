#if GW_DIAGNOSTIC_ENTRY
import AppKit
import AVFoundation

/// Exercise the real directory watcher and decoders in the diagnostic sandbox.
/// Never read or write the user's selection in this probe.
@MainActor
enum GWRefreshProbe {
    private struct Request {
        let presentationMode = "locked"
        let activityState: String
        let size: CGSize
    }

    private static func wait(_ label: String, until condition: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(10)
        while !condition() {
            guard Date() < deadline else { throw GWError(50, label) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    static func run() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = root.appendingPathComponent("test", isDirectory: true)
        let config = folder.appendingPathComponent("config.json")
        let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: permissions)
        defer { try? fm.removeItem(at: root) }
        let (demo, sample) = try GWConfiguration.load(directory: folder)
        func save(_ gravity: String) throws -> UUID {
            let id = UUID()
            let name = id.uuidString + ".mov"
            let file = folder.appendingPathComponent(name)
            try fm.copyItem(at: sample, to: file)
            let next = GWConfiguration(schemaVersion: 1, assetID: id, videoFileName: name,
                                       gravity: gravity, isMuted: true)
            let pending = folder.appendingPathComponent(id.uuidString + ".json")
            try JSONEncoder().encode(next).write(to: pending)
            guard chmod(file.path, 0o600) == 0, chmod(pending.path, 0o600) == 0,
                  rename(pending.path, config.path) == 0 else { throw GWError(51, "Fixture save failed") }
            return id
        }

        let registry = GWSurfaces(directory: folder)
        defer { registry.removeAll() }
        var screens = [GWVideoSurface]()
        let sizes = [CGSize(width: 640, height: 400), CGSize(width: 640, height: 360),
                     CGSize(width: 360, height: 640)]
        for (index, size) in sizes.enumerated() {
            let request = GWRequest(Request(activityState: "active", size: size))
            let surface = try GWVideoSurface(config: demo, video: sample, request: request)
            screens.append(surface)
            registry.install(surface, key: String(index), owner: UUID(), request: request) { _ in }
        }
        try wait("startup") { screens.allSatisfy { $0.frameCount >= 3 } }
        let contextIDs = screens.map { $0.context.contextId }
        let initial = screens.map { $0.player }
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: permissions)
        let first = try save("fit")
        try wait("first selection after demo") {
            screens.allSatisfy { $0.assetID == first && $0.layer.videoGravity == .resizeAspect }
        }
        guard initial.allSatisfy({ $0.currentItem == nil }) else { throw GWError(52, "Old players retained") }
        let oldFrames = screens.map { $0.frameCount }
        let second = try save("fill")
        try wait("three live replacements") {
            screens.enumerated().allSatisfy { index, s in
                s.assetID == second && s.frameCount >= oldFrames[index] + 5 && s.sampledSignatures.count >= 2
                    && s.layer.videoGravity == .resizeAspectFill && s.player.isMuted
                    && ((s.player.currentItem?.asset as? AVURLAsset)?.url.lastPathComponent == second.uuidString + ".mov")
            }
        }
        let paused = screens[2]
        paused.update(GWRequest(Request(activityState: "inactive", size: sizes[2])))
        let pausedCount = paused.frameCount
        _ = try save("fit")
        let latest = try save("fill")
        try wait("newest choice wins") {
            screens.prefix(2).allSatisfy { $0.assetID == latest } && paused.requestedID == latest
        }
        guard paused.frameCount == pausedCount, paused.player.rate == 0 else {
            throw GWError(53, "Inactive display resumed early")
        }
        paused.update(GWRequest(Request(activityState: "active", size: sizes[2])))
        try wait("paused display catches up") { paused.assetID == latest }
        try fm.removeItem(at: config)
        try wait("reset to demo") { screens.allSatisfy { $0.assetID == demo.assetID } }
        guard screens.map({ $0.context.contextId }) == contextIDs else {
            throw GWError(54, "Wallpaper context changed")
        }
    }
}
#endif
