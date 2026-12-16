import Foundation

/// Keeps filesystem races deterministic: the test decides which copy finishes first.
final class ControlledImport {
    private var pending: [String: CheckedContinuation<Void, Never>] = [:]

    func copy(_ source: URL, to destination: URL) async throws {
        await withCheckedContinuation { pending[source.lastPathComponent] = $0 }
        try FileManager.default.copyItem(at: source, to: destination)
    }

    func hasStarted(_ name: String) -> Bool { pending[name] != nil }
    func finish(_ name: String) { pending.removeValue(forKey: name)?.resume() }
    func finishAll() {
        let continuations = Array(pending.values)
        pending.removeAll()
        for continuation in continuations { continuation.resume() }
    }
}

enum TestWait {
    static func until(_ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw CocoaError(.fileReadUnknown)
    }
}
