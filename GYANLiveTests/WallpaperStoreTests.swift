import Foundation
import Testing
@testable import GYANLive

struct WallpaperStoreTests {
    @Test(arguments: [false, true])
    func removedSlotCannotBeRecreatedByAnUnfinishedCopy(removeEverything: Bool) async throws {
        let root = tempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("clip.mp4")
        try Data("video".utf8).write(to: source)
        let gate = ControlledImport()
        defer { gate.finishAll() }
        let directory = root.appendingPathComponent("store")
        let store = WallpaperStore(directory: directory, copyFile: { try await gate.copy($0, to: $1) })
        let slot = WallpaperSlot.display(uuid: "external")
        let task = Task { try await store.importCopy(of: source, slot: slot) }
        try await TestWait.until { gate.hasStarted("clip.mp4") }
        if removeEverything { store.removeAll() } else { store.remove(slot) }
        gate.finish("clip.mp4")
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(store.importedURL(named: "clip.mp4", slot: slot) == nil)
    }

    @Test func newerImportWinsEvenWhenTheOlderCopyFinishesLast() async throws {
        let root = tempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let a = root.appendingPathComponent("a.mp4"), b = root.appendingPathComponent("b.mp4")
        try Data("old".utf8).write(to: a)
        try Data("new".utf8).write(to: b)
        let gate = ControlledImport()
        defer { gate.finishAll() }
        let store = WallpaperStore(directory: root.appendingPathComponent("store"),
                                   copyFile: { try await gate.copy($0, to: $1) })
        let first = Task { try await store.importCopy(of: a, slot: .all) }
        try await TestWait.until { gate.hasStarted("a.mp4") }
        let second = Task { try await store.importCopy(of: b, slot: .all) }
        try await TestWait.until { gate.hasStarted("b.mp4") }
        gate.finish("b.mp4")
        let latest = try await second.value
        gate.finish("a.mp4")
        await #expect(throws: CancellationError.self) { try await first.value }
        #expect(try Data(contentsOf: latest) == Data("new".utf8))
        #expect(store.importedURL(named: "a.mp4", slot: .all) == nil)
    }

    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("gyanlive-store-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func importsCopyAndKeepsOnlyOne() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = WallpaperStore(directory: dir)

        let a = FileManager.default.temporaryDirectory.appendingPathComponent("a-\(UUID().uuidString).mp4")
        let b = FileManager.default.temporaryDirectory.appendingPathComponent("b-\(UUID().uuidString).mp4")
        try Data("aaa".utf8).write(to: a); try Data("bbbb".utf8).write(to: b)
        defer { try? FileManager.default.removeItem(at: a); try? FileManager.default.removeItem(at: b) }

        let copyA = try await store.importCopy(of: a, slot: .all)
        #expect(store.importedURL(named: copyA.lastPathComponent, slot: .all) != nil)
        #expect(try Data(contentsOf: copyA) == Data("aaa".utf8))

        let copyB = try await store.importCopy(of: b, slot: .all)
        #expect(store.importedURL(named: copyB.lastPathComponent, slot: .all) != nil)
        #expect(store.importedURL(named: copyA.lastPathComponent, slot: .all) == nil)

        store.removeAll()
        #expect(store.importedURL(named: copyB.lastPathComponent, slot: .all) == nil)
    }

    @Test func slotsAreIndependentAndOverridesAreTracked() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = WallpaperStore(directory: dir)
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("f-\(UUID().uuidString).mp4")
        try Data("x".utf8).write(to: f)
        defer { try? FileManager.default.removeItem(at: f) }

        let slot = WallpaperSlot.display(uuid: "ABC")
        let copy = try await store.importCopy(of: f, slot: slot)
        _ = try await store.importCopy(of: f, slot: .all)
        #expect(store.importedURL(named: copy.lastPathComponent, slot: slot) != nil)
        store.remove(.all)
        #expect(store.importedURL(named: copy.lastPathComponent, slot: slot) != nil)

        let s = InMemorySettingsStore()
        let m = ConfigurationManager(store: s)
        m.setImportedWallpaperName("clip.mp4", for: slot)
        #expect(m.overrideDisplayUUIDs == ["ABC"])
        #expect(ConfigurationManager(store: s).importedWallpaperName(for: slot) == "clip.mp4")
        m.setImportedWallpaperName(nil, for: slot)
        #expect(m.overrideDisplayUUIDs.isEmpty)
    }

    @Test func migratesLegacyImportIntoDefaultSlot() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: dir.appendingPathComponent("old.mp4"))

        let store = WallpaperStore(directory: dir)
        let url = store.importedURL(named: "old.mp4", slot: .all)
        #expect(url?.path.hasSuffix("/default/old.mp4") == true)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("old.mp4").path) == false)
    }
}
