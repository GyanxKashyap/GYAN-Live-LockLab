import AVFoundation
import Foundation

/// Wraps AVQueuePlayer + AVPlayerLooper. The only file that talks to AVFoundation
/// playback APIs. Everything above it sees `PlaybackState`.
final class PlaybackManager {
    /// Exposed so VideoRenderer can attach AVPlayerLayers. One player, many layers.
    let player: AVQueuePlayer

    private(set) var state: PlaybackState = .idle {
        didSet {
            guard state != oldValue else { return }
            Log.playback.info("Playback state: \(String(describing: self.state), privacy: .public)")
            onStateChange?(state)
        }
    }
    var onStateChange: ((PlaybackState) -> Void)?

    private var looper: AVPlayerLooper?
    private var item: AVPlayerItem?
    private var statusObservation: NSKeyValueObservation?
    private var looperObservation: NSKeyValueObservation?
    private var failureObserver: NSObjectProtocol?

    /// Decode cap. Nil means native resolution. The looper plays *copies* of the
    /// template item, so the cap must reach every queued copy, not just the template.
    var maximumResolution: CGSize? {
        didSet { applyMaximumResolution() }
    }

    private func applyMaximumResolution() {
        let size = maximumResolution ?? .zero
        item?.preferredMaximumResolution = size
        for queued in player.items() {
            queued.preferredMaximumResolution = size
        }
        if let looper {
            for copy in looper.loopingPlayerItems {
                copy.preferredMaximumResolution = size
            }
        }
    }

    init() {
        player = AVQueuePlayer()
        player.isMuted = true
        // Default is true. Left alone, a looping wallpaper would stop the display
        // from ever sleeping.
        player.preventsDisplaySleepDuringVideoPlayback = false
        // Local files: no need to buffer ahead before starting.
        player.automaticallyWaitsToMinimizeStalling = false
    }

    /// Validate and prepare the file. Throws if the file is missing or not playable.
    func load(url: URL) async throws {
        stop()
        state = .loading

        let asset = AVURLAsset(url: url)
        let playable: Bool
        do {
            playable = try await asset.load(.isPlayable)
        } catch {
            state = .failed("Couldn't read the file")
            throw error
        }
        guard playable else {
            state = .failed("This file can't be played")
            throw PlaybackError.notPlayable
        }

        let item = AVPlayerItem(asset: asset)
        item.preferredMaximumResolution = maximumResolution ?? .zero
        self.item = item
        observe(item)

        // The looper enqueues copies of the template item so playback never
        // hits the end. This is what makes the loop seamless.
        let looper = AVPlayerLooper(player: player, templateItem: item)
        self.looper = looper
        observe(looper)

        // The looper enqueues its copies on the next run-loop turn. Re-apply the cap
        // once they exist in case it changed between load and now.
        Task { [weak self, weak item] in
            try? await Task.sleep(for: .milliseconds(20))
            guard let self, self.item === item else { return }
            self.applyMaximumResolution()
        }

        Log.playback.info("Loaded \(url.lastPathComponent, privacy: .private)")
    }

    func play() {
        guard item != nil, !state.isFailed else { return }
        player.play()
        state = .playing
    }

    func pause() {
        guard state == .playing else { return }
        player.pause()
        state = .paused
    }

    func stop() {
        player.pause()
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
        statusObservation = nil
        looperObservation = nil
        if let failureObserver {
            NotificationCenter.default.removeObserver(failureObserver)
            self.failureObserver = nil
        }
        item = nil
        state = .idle
    }

    // MARK: - Failure observation

    private func observe(_ item: AVPlayerItem) {
        // KVO fires on an arbitrary thread; hop to the main actor before touching state.
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let message = item.error?.localizedDescription ?? "Unknown playback error"
            Task { @MainActor [weak self] in
                guard let self, self.item === item else { return }
                self.fail(message)
            }
        }
        failureObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let failedItem = note.object as? AVPlayerItem else { return }
            let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            let message = error?.localizedDescription ?? "Playback stopped unexpectedly"
            Task { @MainActor [weak self] in
                guard let self, self.owns(failedItem) else { return }
                self.fail(message)
            }
        }
    }

    private func observe(_ looper: AVPlayerLooper) {
        looperObservation = looper.observe(\.status, options: [.new]) { [weak self] looper, _ in
            guard looper.status == .failed else { return }
            let message = looper.error?.localizedDescription ?? "Looping failed"
            Task { @MainActor [weak self] in
                guard let self, self.looper === looper else { return }
                self.fail(message)
            }
        }
    }

    /// Looper notifications come from copies of the template. Ignore other
    /// displays' players and callbacks queued before this manager was stopped.
    private func owns(_ candidate: AVPlayerItem) -> Bool {
        item === candidate || player.currentItem === candidate
            || player.items().contains { $0 === candidate }
            || (looper?.loopingPlayerItems.contains { $0 === candidate } ?? false)
    }

    private func fail(_ message: String) {
        Log.playback.error("Playback failed: \(message, privacy: .public)")
        player.pause()
        state = .failed(message)
    }
}

enum PlaybackError: Error {
    case notPlayable
}
