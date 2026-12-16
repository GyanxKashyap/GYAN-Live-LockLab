import AppKit
import AVFoundation
import CoreImage
import CoreMedia
import QuartzCore

/// A replacement decodes independently until it has a frame ready to display.
@MainActor
private final class GWMovie {
    let config: GWConfiguration
    let url: URL
    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var output: AVPlayerItemVideoOutput?
    private weak var outputItem: AVPlayerItem?
    var orientation = CGAffineTransform.identity
    var deadline: CFTimeInterval = 0

    init(_ config: GWConfiguration, _ url: URL) {
        self.config = config
        self.url = url
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.isMuted = true
        player.volume = 0
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
    }

    func nextFrame() -> CVPixelBuffer? {
        guard let item = player.currentItem else { return nil }
        if outputItem !== item {
            detachOutput()
            let reader = AVPlayerItemVideoOutput(pixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Int]()
            ])
            item.add(reader)
            output = reader
            outputItem = item
        }
        guard let output else { return nil }
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: time) else { return nil }
        return output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
    }

    func detachOutput() {
        if let output, let outputItem { outputItem.remove(output) }
        output = nil
        outputItem = nil
    }

    func stop() {
        player.pause()
        detachOutput()
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
    }
}

/// One player/output/display-layer per host surface. Frames stay in memory; no capture files.
/// Remote-context sample-buffer composition follows the system wallpaper pipeline rather
/// than creating an NSWindow in the desktop or login session.
@MainActor
final class GWVideoSurface {
    let context: CAContext
    let root = CALayer()
    let layer = AVSampleBufferDisplayLayer()
    private let backing = CALayer()
    private let imageContext = CIContext(options: [.cacheIntermediates: false])
    private var current: GWMovie
    private var replacement: GWMovie?
    var player: AVQueuePlayer { current.player }
    var assetID: UUID { current.config.assetID }
    var requestedID: UUID { replacement?.config.assetID ?? assetID }
    private var timer: Timer?
    private var startup: ((Bool) -> Void)?
    private var deadline = Date.distantPast
    private(set) var frameCount = 0
    private(set) var sampledSignatures = Set<UInt64>()
    private(set) var lastBuffer: CVPixelBuffer?
    // Log once per host transition, without storing video data or file names.
    private var pendingFrameCheck: (mode: String, start: Int)?
    private var wantsPlayback: Bool
    private var sleeping = false
    private var stopped = false
    private var playing = false
    private var lastFrameTime = CACurrentMediaTime()
    private var recoveryAttempts = 0
    private var sleepObservers = [NSObjectProtocol]()
    private var orientation: CGAffineTransform { current.orientation }

    init(config: GWConfiguration, video: URL, request: GWRequest) throws {
        guard CAContext.responds(to: NSSelectorFromString("remoteContext")) else { throw GWError(20, "Remote CAContext is unavailable") }
        let options = request.displayID.map { ["displayId": $0] } ?? [:]
        let raw = options.isEmpty ? CAContext.remoteContext() : CAContext.remoteContext(withOptions: options)
        guard let remote = raw as? CAContext, remote.contextId != 0 else { throw GWError(21, "Could not create wallpaper remote context") }
        context = remote
        current = GWMovie(config, video)
        wantsPlayback = request.shouldPlay
        pendingFrameCheck = wantsPlayback ? (request.mode ?? "unknown", frameCount) : nil
        guard GWUseRemoteVideoComposition(layer) else { throw GWError(22, "Remote video composition SPI is unsupported") }
        root.frame = CGRect(origin: .zero, size: request.size)
        root.contentsScale = request.scale
        root.backgroundColor = NSColor.black.cgColor
        layer.frame = root.bounds
        layer.videoGravity = config.gravity == "fit" ? .resizeAspect : .resizeAspectFill
        backing.contentsGravity = config.gravity == "fit" ? .resizeAspect : .resizeAspectFill
        root.addSublayer(backing)
        root.addSublayer(layer)
        context.layer = root
        CATransaction.flush()
        applyGeometry()
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            sleepObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setSleeping(true) }
            })
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            sleepObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setSleeping(false) }
            })
        }
    }

    func start(completion: @escaping (Bool) -> Void) {
        guard !stopped, startup == nil, timer == nil else { completion(false); return }
        startup = completion
        deadline = Date().addingTimeInterval(5)
        playing = wantsPlayback && !sleeping
        lastFrameTime = CACurrentMediaTime()
        // A frozen desktop still needs its first real frame. Pause immediately after it lands.
        player.play()
        if playing, let replacement { startReplacement(replacement) }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
        loadOrientation(for: current)
    }

    private func loadOrientation(for movie: GWMovie) {
        let asset = AVURLAsset(url: movie.url)
        Task { [weak self, weak movie] in
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let transform = try? await track.load(.preferredTransform),
                  let self, let movie, !self.stopped else { return }
            movie.orientation = transform
            if self.current === movie { self.applyGeometry() }
        }
    }

    func select(_ config: GWConfiguration, video: URL) {
        guard !stopped, requestedID != config.assetID else { return }
        replacement?.stop()
        replacement = nil
        guard config.assetID != assetID else { return }
        let movie = GWMovie(config, video)
        replacement = movie
        loadOrientation(for: movie)
        if playing { startReplacement(movie) }
    }

    private func startReplacement(_ movie: GWMovie) {
        movie.deadline = CACurrentMediaTime() + 8
        movie.player.play()
    }

    private func tick() {
        guard !stopped else { return }
        if playing, let movie = replacement {
            if let frame = movie.nextFrame(), enqueue(frame) {
                current.stop()
                current = movie
                replacement = nil
                backing.contents = nil
                let fit = movie.config.gravity == "fit"
                layer.videoGravity = fit ? .resizeAspect : .resizeAspectFill
                backing.contentsGravity = fit ? .resizeAspect : .resizeAspectFill
                applyGeometry()
                sampledSignatures.removeAll()
                pendingFrameCheck = ("refresh", frameCount)
                recordFrame(frame)
                GWLog("video refreshed context=\(context.contextId)")
                return
            }
            if CACurrentMediaTime() > movie.deadline {
                movie.stop()
                replacement = nil
                GWLog("replacement timed out, keeping previous video context=\(context.contextId)")
            }
        }
        if let frame = current.nextFrame(), enqueue(frame) { recordFrame(frame) }
        if startup != nil && Date() > deadline {
            let callback = startup; startup = nil
            callback?(false)
            stop()
            return
        }
        // AVPlayer/VideoOutput can remain nominally ready after the media
        // services lose their decoder during a long sleep. Recover even when
        // no failure notification arrives, with bounded retries while visible.
        if startup == nil, playing, CACurrentMediaTime() - lastFrameTime > 3, recoveryAttempts < 3 {
            recoveryAttempts += 1
            lastFrameTime = CACurrentMediaTime()
            holdLastFrame()
            restorePresentation()
            rebuildPlayer()
            player.play()
            GWLog("recovering stalled video context=\(context.contextId) attempt=\(recoveryAttempts)")
        }
    }

    @discardableResult
    private func enqueue(_ buffer: CVPixelBuffer) -> Bool {
        var description: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescriptionOut: &description) == noErr,
              let description else { return false }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer,
                formatDescription: description, sampleTiming: &timing, sampleBufferOut: &sample) == noErr, let sample else { return false }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) {
            let dictionary = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dictionary, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        if layer.sampleBufferRenderer.requiresFlushToResumeDecoding { layer.sampleBufferRenderer.flush() }
        guard layer.sampleBufferRenderer.isReadyForMoreMediaData else { return false }
        layer.sampleBufferRenderer.enqueue(sample)
        return true
    }

    private func recordFrame(_ buffer: CVPixelBuffer) {
        lastBuffer = buffer
        lastFrameTime = CACurrentMediaTime()
        recoveryAttempts = 0
        frameCount += 1
        if let check = pendingFrameCheck, frameCount - check.start >= 8 {
            GWLog("submitted 8 frames context=\(context.contextId) mode=\(check.mode) renderer=\(layer.sampleBufferRenderer.status.rawValue)")
            pendingFrameCheck = nil
        }
        if sampledSignatures.count < 12 { sampledSignatures.insert(Self.signature(buffer)) }
        CATransaction.flush()
        if let callback = startup {
            startup = nil
            if !wantsPlayback || sleeping {
                holdLastFrame()
                player.pause(); timer?.invalidate(); timer = nil
            }
            callback(true)
        }
    }

    func update(_ request: GWRequest) {
        guard !stopped else { return }
        root.frame = CGRect(origin: .zero, size: request.size)
        root.contentsScale = request.scale
        applyGeometry()
        wantsPlayback = request.shouldPlay
        pendingFrameCheck = wantsPlayback ? (request.mode ?? "unknown", frameCount) : nil
        reconcilePlayback()
        CATransaction.flush()
    }

    func setSleeping(_ value: Bool) {
        guard !stopped, sleeping != value else { return }
        sleeping = value
        if !value {
            // The compositor may discard its displayed image during sleep.
            // Republish a retained frame even if the host is still inactive.
            restorePresentation()
        }
        reconcilePlayback()
    }

    private func reconcilePlayback() {
        guard !stopped else { return }
        let shouldPlay = wantsPlayback && !sleeping
        let resuming = shouldPlay && !playing
        let pausing = !shouldPlay && playing
        playing = shouldPlay
        if shouldPlay {
            if resuming {
                lastFrameTime = CACurrentMediaTime()
                recoveryAttempts = 0
                restorePresentation()
                current.detachOutput()
                if let replacement { startReplacement(replacement) }
                if player.currentItem == nil || player.status == .failed { rebuildPlayer() }
            }
            player.play()
            if timer == nil {
                timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.tick() }
                }
                if let timer { RunLoop.main.add(timer, forMode: .common) }
            }
        } else if startup == nil {
            replacement?.player.pause()
            if pausing || backing.contents == nil { holdLastFrame() }
            player.pause(); timer?.invalidate(); timer = nil
        }
    }

    private func holdLastFrame() {
        guard let lastBuffer, let image = imageContext.createCGImage(CIImage(cvPixelBuffer: lastBuffer),
            from: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(lastBuffer), height: CVPixelBufferGetHeight(lastBuffer))) else { return }
        // A normal image backing survives a video-renderer flush. Capture only
        // at lifecycle transitions/recovery, never on the per-frame path.
        CATransaction.begin(); CATransaction.setDisableActions(true)
        backing.contents = image
        CATransaction.commit(); CATransaction.flush()
    }

    private func restorePresentation() {
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true)
        if let lastBuffer { enqueue(lastBuffer) }
        CATransaction.flush()
    }

    private func rebuildPlayer() {
        current.stop()
        let movie = GWMovie(current.config, current.url)
        movie.orientation = current.orientation
        current = movie
        loadOrientation(for: movie)
    }

    private func applyGeometry() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        // AVPlayerItemVideoOutput pixels carry natural track orientation. Rotate the display
        // layer for quarter-turn tracks without stretching its aspect-fill content.
        let quarterTurn = abs(orientation.b) > 0.5 && abs(orientation.c) > 0.5
        for output in [backing, layer] {
            output.setAffineTransform(.identity)
            output.bounds = CGRect(origin: .zero, size: quarterTurn ? CGSize(width: root.bounds.height, height: root.bounds.width) : root.bounds.size)
            output.position = CGPoint(x: root.bounds.midX, y: root.bounds.midY)
            output.setAffineTransform(CGAffineTransform(a: orientation.a, b: orientation.b, c: orientation.c, d: orientation.d, tx: 0, ty: 0))
        }
        CATransaction.commit()
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        sleepObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        sleepObservers.removeAll()
        timer?.invalidate(); timer = nil
        replacement?.stop()
        replacement = nil
        current.stop()
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true)
        layer.removeFromSuperlayer()
        context.layer = nil
        backing.contents = nil
        lastBuffer = nil
        let callback = startup; startup = nil
        callback?(false)
        CATransaction.flush()
    }

    private static func signature(_ buffer: CVPixelBuffer) -> UInt64 {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return 0 }
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        let length = CVPixelBufferGetBytesPerRow(buffer) * CVPixelBufferGetHeight(buffer)
        var hash: UInt64 = 1469598103934665603
        for index in stride(from: 0, to: length, by: max(1, length / 1024)) { hash = (hash ^ UInt64(bytes[index])) &* 1099511628211 }
        return hash
    }
}
