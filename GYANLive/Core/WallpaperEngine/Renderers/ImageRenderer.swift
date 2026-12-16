import AppKit
import ImageIO

/// Shows one still image on every display.
/// Decodes once, at no more than the size the largest display can show, and
/// shares the CGImage across surfaces. Decoding through the thumbnail API also
/// applies EXIF orientation, so rotated phone photos come out upright.
final class ImageRenderer: WallpaperRenderer {
    private let source: CGImageSource
    private let pixelSize: CGSize
    private var maxPixelSize = CGSize(width: 1920, height: 1080)
    private var image: CGImage?
    private var scaling: ScalingMode = .fill
    /// Live surfaces, held weakly so the engine's teardown frees them.
    private let views = NSHashTable<NSView>.weakObjects()

    /// Returns nil if the file cannot be read as an image. The reason is logged.
    init?(url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat
        else {
            Log.engine.error("Image could not be read: \(url.lastPathComponent, privacy: .private)")
            return nil
        }
        self.source = source
        self.pixelSize = CGSize(width: width, height: height)
    }

    /// Decode size in pixels for `maxPixelSize`. Guarantees the image can cover
    /// the display in Fill mode without upscaling, whatever its orientation.
    static func decodeLongestSide(imageSize: CGSize, maxPixelSize: CGSize) -> Int {
        let longest = max(imageSize.width, imageSize.height)
        let shortest = min(imageSize.width, imageSize.height)
        guard shortest > 0 else { return Int(longest) }
        let needed = max(maxPixelSize.width, maxPixelSize.height) / shortest
        return Int(min(longest, (longest * needed).rounded(.up)))
    }

    private func decodedImage() -> CGImage? {
        if let image { return image }
        let side = Self.decodeLongestSide(imageSize: pixelSize, maxPixelSize: maxPixelSize)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
            kCGImageSourceShouldCache: false,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            Log.engine.error("Image could not be decoded")
            return nil
        }
        self.image = image
        Log.engine.info("Image decoded at \(image.width)x\(image.height) from \(Int(self.pixelSize.width))x\(Int(self.pixelSize.height))")
        return image
    }

    func makeView(for display: Display) -> NSView {
        let view = NSView(frame: CGRect(origin: .zero, size: display.frame.size))
        view.wantsLayer = true
        if let layer = view.layer {
            layer.contents = decodedImage()
            layer.contentsGravity = scaling.layerGravity
            layer.masksToBounds = true
            layer.contentsScale = display.scale
            layer.backgroundColor = NSColor.black.cgColor
        }
        views.add(view)
        return view
    }

    func play() {}
    func pause() {}
    func stop() {
        views.removeAllObjects()
        image = nil
    }

    func apply(maxPixelSize: CGSize) {
        guard maxPixelSize != self.maxPixelSize else { return }
        let oldSide = Self.decodeLongestSide(imageSize: pixelSize, maxPixelSize: self.maxPixelSize)
        let newSide = Self.decodeLongestSide(imageSize: pixelSize, maxPixelSize: maxPixelSize)
        self.maxPixelSize = maxPixelSize
        // Only re-decode when a bigger display arrived; a smaller cap can keep the
        // existing image, which is merely larger than necessary.
        guard newSide > oldSide, image != nil else { return }
        image = nil
        let fresh = decodedImage()
        for view in views.allObjects {
            view.layer?.contents = fresh
        }
    }

    func apply(_ scaling: ScalingMode) {
        self.scaling = scaling
        for view in views.allObjects {
            view.layer?.contentsGravity = scaling.layerGravity
        }
    }
}
