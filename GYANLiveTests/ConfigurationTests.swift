import Foundation
import Testing
@testable import GYANLive

struct ConfigurationTests {
    @Test func defaults() {
        let config = AppConfiguration()
        #expect(config.performanceMode == .balanced)
        #expect(config.scaling == .fill)
        #expect(config.pauseOnBattery == false)
        #expect(config.launchAtLogin == false)
    }

    @Test func roundTripsThroughJSON() throws {
        var config = AppConfiguration()
        config.performanceMode = .batterySaver
        config.scaling = .fit
        config.pauseOnBattery = true
        let data = try JSONEncoder().encode(config)
        #expect(try JSONDecoder().decode(AppConfiguration.self, from: data) == config)
    }

    @Test func missingKeysFallBackToDefaults() throws {
        let data = Data(#"{"scaling":"fit"}"#.utf8)
        let config = try JSONDecoder().decode(AppConfiguration.self, from: data)
        #expect(config.scaling == .fit)
        #expect(config.performanceMode == .balanced)
    }

    @Test func unknownEnumValueFailsLoudly() {
        let data = Data(#"{"performanceMode":"turbo"}"#.utf8)
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(AppConfiguration.self, from: data)
        }
    }

    @Test func managerNotifiesOnlyOnRealChange() {
        let manager = ConfigurationManager(store: InMemorySettingsStore())
        var count = 0
        manager.onChange = { _ in count += 1 }

        manager.configuration.scaling = .fit
        manager.configuration.scaling = .fit
        manager.configuration.performanceMode = .quality
        #expect(count == 2)
    }

    @Test func batterySaverMapsToReducedQuality() {
        #expect(PerformanceMode.batterySaver.renderQuality == .reduced)
        #expect(PerformanceMode.balanced.renderQuality == .full)
        #expect(PerformanceMode.quality.renderQuality == .full)
    }
}
