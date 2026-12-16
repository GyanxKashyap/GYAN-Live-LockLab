import AppKit
import UniformTypeIdentifiers

/// Wraps NSOpenPanel. In a menu-bar-only app the panel would open behind the
/// frontmost app unless we activate first.
enum FilePickerService {
    static func pickWallpaper() -> URL? {
        pick(types: [.movie, .image], message: "Choose a video or image to use as your wallpaper")
    }

    private static func pick(types: [UTType], message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canCreateDirectories = false
        panel.message = message

        NSApp.activate()
        let response = panel.runModal()
        return response == .OK ? panel.url : nil
    }
}
