import Testing
@testable import GYANLive

struct LogTests {
    @Test func subsystemIsTheBundleIdentifier() {
        #expect(Log.subsystem == "com.gyan.GYANLiveLockLab")
    }
}
