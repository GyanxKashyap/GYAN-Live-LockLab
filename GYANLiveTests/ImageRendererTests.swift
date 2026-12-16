import AppKit
import Testing
@testable import GYANLive

struct ImageRendererTests {
    private func writeTestPNG(width: Int = 4, height: Int = 2) throws -> URL {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        let data = try #require(rep.representation(using: .png, properties: [:]))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gyanlive-test-\(UUID().uuidString).png")
        try data.write(to: url)
        return url
    }

    @Test func loadsValidImageAndFillsLayer() throws {
        let url = try writeTestPNG()
        defer { try? FileManager.default.removeItem(at: url) }

        let renderer = try #require(ImageRenderer(url: url))
        let display = Display(id: 7, frame: CGRect(x: 0, y: 0, width: 800, height: 600), scale: 2)
        let view = renderer.makeView(for: display)

        #expect(view.frame.size == CGSize(width: 800, height: 600))
        #expect(view.layer?.contents != nil)
        #expect(view.layer?.contentsGravity == .resizeAspectFill)
        #expect(view.layer?.contentsScale == 2)
    }

    @Test func decodesNoLargerThanTheDisplayNeeds() throws {
        let url = try writeTestPNG(width: 800, height: 400)
        defer { try? FileManager.default.removeItem(at: url) }

        let renderer = try #require(ImageRenderer(url: url))
        renderer.apply(maxPixelSize: CGSize(width: 200, height: 100))
        let display = Display(id: 1, frame: CGRect(x: 0, y: 0, width: 200, height: 100), scale: 1)
        let view = renderer.makeView(for: display)
        let image = try #require(view.layer?.contents as! CGImage?)
        // Short side (400) must reach the display's long side (200): scale 0.5 -> 400x200.
        #expect(image.width == 400)
        #expect(image.height == 200)
    }

    @Test func decodeSizeCoversDisplayInAnyOrientation() {
        // Portrait 3000x6000 on a 1920x1080 display: short side must reach 1920.
        let side = ImageRenderer.decodeLongestSide(
            imageSize: CGSize(width: 3000, height: 6000),
            maxPixelSize: CGSize(width: 1920, height: 1080)
        )
        #expect(side == 3840)
        // Never upscale beyond the original.
        let small = ImageRenderer.decodeLongestSide(
            imageSize: CGSize(width: 640, height: 480),
            maxPixelSize: CGSize(width: 1920, height: 1080)
        )
        #expect(small == 640)
    }

    @Test func returnsNilForMissingFile() {
        #expect(ImageRenderer(url: URL(fileURLWithPath: "/nonexistent/nothing.png")) == nil)
    }

    @Test func returnsNilForNonImage() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gyanlive-test-\(UUID().uuidString).png")
        try Data("not an image".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ImageRenderer(url: url) == nil)
    }
}
