import AppKit
import AVFoundation

/// Plays one looping video on every display through a single shared player.
final class VideoRenderer: WallpaperRenderer {
    private let playback = PlaybackManager()
    private var scaling: ScalingMode = .fill
    private let views = NSHashTable<PlayerLayerView>.weakObjects()

    var onStateChange: ((PlaybackState) -> Void)? {
        get { playback.onStateChange }
        set { playback.onStateChange = newValue }
    }
    var state: PlaybackState { playback.state }

    /// Must succeed before the renderer is handed to the engine.
    func load(url: URL) async throws {
        try await playback.load(url: url)
    }

    func makeView(for display: Display) -> NSView {
        let view = PlayerLayerView(
            player: playback.player,
            gravity: scaling.videoGravity,
            frame: CGRect(origin: .zero, size: display.frame.size)
        )
        views.add(view)
        return view
    }

    func play() { playback.play() }
    func pause() { playback.pause() }

    func stop() {
        playback.stop()
        views.removeAllObjects()
    }

    func apply(maxPixelSize: CGSize) {
        playback.maximumResolution = maxPixelSize
    }

    func apply(_ scaling: ScalingMode) {
        self.scaling = scaling
        for view in views.allObjects {
            view.playerLayer?.videoGravity = scaling.videoGravity
        }
    }
}

private extension ScalingMode {
    var videoGravity: AVLayerVideoGravity {
        self == .fill ? .resizeAspectFill : .resizeAspect
    }
}

/// An NSView whose backing layer is an AVPlayerLayer. AppKit creates the layer
/// lazily through makeBackingLayer and keeps its contentsScale in sync with the
/// window's display, so Retina and external displays both render correctly.
private final class PlayerLayerView: NSView {
    private let player: AVPlayer
    private let gravity: AVLayerVideoGravity

    var playerLayer: AVPlayerLayer? { layer as? AVPlayerLayer }

    init(player: AVPlayer, gravity: AVLayerVideoGravity, frame: CGRect) {
        self.player = player
        self.gravity = gravity
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PlayerLayerView is not loaded from a nib")
    }

    override func makeBackingLayer() -> CALayer {
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = gravity
        layer.backgroundColor = NSColor.black.cgColor
        return layer
    }
}
