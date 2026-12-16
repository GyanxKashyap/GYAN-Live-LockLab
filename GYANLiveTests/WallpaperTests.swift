import Foundation
import Testing
@testable import GYANLive

struct WallpaperTests {
    @Test func classifiesImagesAndMovies() {
        #expect(Wallpaper(url: URL(fileURLWithPath: "/a/sunset.jpg")) == .image(URL(fileURLWithPath: "/a/sunset.jpg")))
        #expect(Wallpaper(url: URL(fileURLWithPath: "/a/loop.mp4")) == .video(URL(fileURLWithPath: "/a/loop.mp4")))
        #expect(Wallpaper(url: URL(fileURLWithPath: "/a/loop.mov")) == .video(URL(fileURLWithPath: "/a/loop.mov")))
        #expect(Wallpaper(url: URL(fileURLWithPath: "/a/notes.txt")) == nil)
    }

    @Test func displayNameDropsExtension() {
        #expect(Wallpaper.image(URL(fileURLWithPath: "/x/My Photo.heic")).displayName == "My Photo")
    }
}

struct PlaybackAggregateTests {
    @Test func aggregatePrefersFailureThenLoadingThenPlaying() {
        #expect(PlaybackState.aggregate([]) == .idle)
        #expect(PlaybackState.aggregate([.paused, .playing]) == .playing)
        #expect(PlaybackState.aggregate([.paused, .paused]) == .paused)
        #expect(PlaybackState.aggregate([.playing, .loading]) == .loading)
        #expect(PlaybackState.aggregate([.playing, .failed("x")]) == .failed("x"))
    }

    @Test func menuTitleReflectsOverridesWhenDefaultIsEmpty() {
        let state = AppState()
        #expect(state.title == "No wallpaper yet")
        #expect(state.hasAnyWallpaper == false)
        state.overrides["A"] = .video(URL(fileURLWithPath: "/v/fireworks.mp4"))
        #expect(state.title == "fireworks")
        #expect(state.hasAnyWallpaper)
        state.overrides["B"] = .video(URL(fileURLWithPath: "/v/blossoms.mp4"))
        #expect(state.title == "2 per-display wallpapers")
        state.wallpaper = .image(URL(fileURLWithPath: "/v/default.jpg"))
        #expect(state.title == "default")
    }
}
