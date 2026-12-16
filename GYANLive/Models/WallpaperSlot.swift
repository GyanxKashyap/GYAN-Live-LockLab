/// Where a wallpaper applies: every display without an override, or one display.
enum WallpaperSlot: Hashable, Sendable {
    case all
    case display(uuid: String)

    /// Key used for persistence and the container store.
    var key: String {
        switch self {
        case .all: "default"
        case .display(let uuid): "display-\(uuid)"
        }
    }
}
