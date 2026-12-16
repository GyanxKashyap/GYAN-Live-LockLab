import Foundation
import Testing
@testable import GYANLive

struct LockVideoTests {
    @Test func stageReplaceRejectAndReset() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true).resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LockVideoStore(root: root)
        let clip = try await TestVideo.write()
        defer { try? FileManager.default.removeItem(at: clip) }
        try await store.save(clip, gravity: "fit")
        let copy = try #require(store.current())
        #expect(copy != clip)
        #expect(try Data(contentsOf: copy) == Data(contentsOf: clip))
        let saved = try JSONDecoder().decode(LockVideoStore.Selection.self, from: Data(contentsOf: store.config))
        #expect(saved.gravity == "fit" && saved.isMuted && saved.schemaVersion == 1)
        for file in [copy, store.config] {
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            #expect(attributes[.posixPermissions] as? Int == 0o600)
        }
        let invalid = root.appendingPathComponent("broken.mov")
        try Data("broken".utf8).write(to: invalid)
        await #expect(throws: (any Error).self) { try await store.save(invalid, gravity: "fill") }
        #expect(store.current() == copy)
        try await store.save(clip, gravity: "fill")
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        let newer = try #require(store.current())
        try store.reset()
        #expect(!FileManager.default.fileExists(atPath: newer.path))
        #expect(store.current() == nil)
        #expect(FileManager.default.fileExists(atPath: clip.path))
    }
}
