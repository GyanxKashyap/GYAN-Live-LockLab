import os

/// One logger per subsystem. Filter in Console.app or with
/// `log stream --predicate 'subsystem == "com.gyan.GYANLiveLockLab"'`.
enum Log {
    static let subsystem = "com.gyan.GYANLiveLockLab"

    static let app         = Logger(subsystem: subsystem, category: "app")
    static let engine      = Logger(subsystem: subsystem, category: "engine")
    static let display     = Logger(subsystem: subsystem, category: "display")
    static let playback    = Logger(subsystem: subsystem, category: "playback")
    static let performance = Logger(subsystem: subsystem, category: "performance")
    static let config      = Logger(subsystem: subsystem, category: "config")
}
