import Foundation

/// Security-scoped bookmarks: the sandbox's way of remembering a file the user
/// picked so it can be reopened after relaunch without asking again.
enum BookmarkService {
    static func makeBookmark(for url: URL) throws -> Data {
        try url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }

    struct Resolved {
        let url: URL
        /// True when the file moved and the bookmark should be recreated.
        let isStale: Bool
    }

    static func resolve(_ data: Data) throws -> Resolved {
        var isStale = false
        let url = try URL(
            resolvingBookmarkData: data,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )
        return Resolved(url: url, isStale: isStale)
    }
}

/// Holds sandbox access to one resolved URL for as long as the object lives.
/// Access is released in deinit, so keep this alive while the file is in use.
final class SecurityScopedAccess {
    let url: URL
    private let granted: Bool

    init(url: URL) {
        self.url = url
        granted = url.startAccessingSecurityScopedResource()
        if !granted {
            // Not an error outside the sandbox or for URLs we already have access to.
            Log.config.debug("Security scope not granted (may be fine outside sandbox)")
        }
    }

    deinit {
        if granted {
            url.stopAccessingSecurityScopedResource()
        }
    }
}
