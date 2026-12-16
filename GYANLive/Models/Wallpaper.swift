import Foundation
import UniformTypeIdentifiers

/// What the user has chosen to show. The engine picks a renderer from the kind.
enum Wallpaper: Equatable, Sendable {
    case image(URL)
    case video(URL)

    var url: URL {
        switch self {
        case .image(let url), .video(let url): url
        }
    }

    /// File name without extension, for the menu.
    var displayName: String {
        url.deletingPathExtension().lastPathComponent
    }

    /// Classify a file by its uniform type. Returns nil for anything that is
    /// neither an image nor a movie.
    init?(url: URL) {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return nil }
        if type.conforms(to: .movie) {
            self = .video(url)
        } else if type.conforms(to: .image) {
            self = .image(url)
        } else {
            return nil
        }
    }
}
