import Testing
@testable import GYANLive

struct PerformanceManagerTests {
    private func resolve(_ edit: (inout SystemSignals) -> Void = { _ in },
                         config editConfig: (inout AppConfiguration) -> Void = { _ in }) -> PerformanceState {
        var s = SystemSignals(); edit(&s)
        var c = AppConfiguration(); editConfig(&c)
        return PerformanceManager.resolve(signals: s, configuration: c)
    }

    @Test func defaultIsActiveFull() {
        #expect(resolve() == .active(.full))
    }

    @Test func batterySaverAndLowPowerReduceQuality() {
        #expect(resolve(config: { $0.performanceMode = .batterySaver }) == .active(.reduced))
        #expect(resolve({ $0.lowPowerMode = true }) == .active(.reduced))
        #expect(resolve(config: { $0.performanceMode = .quality }) == .active(.full))
    }

    @Test func eachSignalSuspendsWithItsReason() {
        #expect(resolve({ $0.userPaused = true }) == .suspended(.userPaused))
        #expect(resolve({ $0.systemAsleep = true }) == .suspended(.systemSleep))
        #expect(resolve({ $0.displaysAsleep = true }) == .suspended(.displaySleep))
        #expect(resolve({ $0.sessionInactive = true }) == .suspended(.sessionInactive))
        #expect(resolve({ $0.allSurfacesHidden = true }) == .suspended(.hidden))
        #expect(resolve({ $0.reduceMotion = true }) == .suspended(.reduceMotion))
    }

    @Test func batteryOnlySuspendsWhenEnabled() {
        #expect(resolve({ $0.onBattery = true }) == .active(.full))
        #expect(resolve({ $0.onBattery = true }, config: { $0.pauseOnBattery = true }) == .suspended(.battery))
    }

    @Test func sleepOutranksUserPauseOutranksHidden() {
        #expect(resolve({ $0.userPaused = true; $0.displaysAsleep = true }) == .suspended(.displaySleep))
        #expect(resolve({ $0.userPaused = true; $0.allSurfacesHidden = true }) == .suspended(.userPaused))
        #expect(resolve({ $0.systemAsleep = true; $0.displaysAsleep = true }) == .suspended(.systemSleep))
    }

    @Test func managerNotifiesOnlyOnDecisionChange() {
        let manager = PerformanceManager(configuration: AppConfiguration())
        var seen: [PerformanceState] = []
        manager.onStateChange = { seen.append($0) }

        manager.update { $0.onBattery = true }          // no effect: pauseOnBattery off
        var config = AppConfiguration(); config.pauseOnBattery = true
        manager.update(configuration: config)            // now suspends
        manager.update { $0.onBattery = false }          // resumes
        manager.update { $0.onBattery = false }          // no change
        #expect(seen == [.suspended(.battery), .active(.full)])
    }

    @Test func wakeAfterSleepResumesUnlessUserPaused() {
        let manager = PerformanceManager(configuration: AppConfiguration())
        manager.update { $0.displaysAsleep = true }
        manager.update { $0.displaysAsleep = false }
        #expect(manager.state == .active(.full))

        manager.update { $0.userPaused = true; $0.displaysAsleep = true }
        manager.update { $0.displaysAsleep = false }
        #expect(manager.state == .suspended(.userPaused))
    }
}
