import Foundation

enum PerformanceMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case quality, balanced, batterySaver

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quality: "Quality"
        case .balanced: "Balanced"
        case .batterySaver: "Battery Saver"
        }
    }

    var detail: String {
        switch self {
        case .quality: "Display-sized resolution with automatic pause rules. Currently matches Balanced."
        case .balanced: "Display-sized resolution with automatic pause rules. Recommended default."
        case .batterySaver: "Caps decoding at 720p and pauses on battery when enabled."
        }
    }

    /// What the renderer should do while the wallpaper is visible.
    var renderQuality: RenderQuality {
        self == .batterySaver ? .reduced : .full
    }
}

enum ScalingMode: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Cover the display, cropping edges.
    case fill
    /// Show the whole frame, letterboxing if needed.
    case fit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fill: "Fill Screen"
        case .fit: "Fit to Screen"
        }
    }
}

/// Everything the user can set. Persisted as a whole in Phase 6.
struct AppConfiguration: Codable, Equatable, Sendable {
    var performanceMode: PerformanceMode = .balanced
    var scaling: ScalingMode = .fill
    var pauseOnBattery: Bool = false
    var launchAtLogin: Bool = false

    init() {}

    // Tolerate missing keys so an older saved configuration still decodes.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        performanceMode = try c.decodeIfPresent(PerformanceMode.self, forKey: .performanceMode) ?? .balanced
        scaling = try c.decodeIfPresent(ScalingMode.self, forKey: .scaling) ?? .fill
        pauseOnBattery = try c.decodeIfPresent(Bool.self, forKey: .pauseOnBattery) ?? false
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
    }
}
