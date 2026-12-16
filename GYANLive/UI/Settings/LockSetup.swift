import SwiftUI
import AVFoundation

struct LockSetup: View {
    let video: LockVideo
    let state: AppState
    let configuration: ConfigurationManager
    private var desktopVideo: URL? {
        if case .video(let file) = state.wallpaper { return file }
        return nil
    }
    private var target: String {
        state.displays.first { CGDisplayIsBuiltin($0.id) != 0 }?.name ?? "the display you want to test"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack(alignment: .bottomLeading) {
                Color.indigo.opacity(0.65)
                if let poster = video.poster { Image(nsImage: poster).resizable().scaledToFill().frame(width: 486, height: 166).clipped() }
                LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 4) {
                    Label("LOCKLAB  •  EXPERIMENTAL", systemImage: "lock.fill").font(.caption.bold())
                    Text(video.custom ? "Your lock video" : "Dusk").font(.largeTitle.bold())
                    Text(video.custom ? "Private local copy · Muted" : "Built-in demo · 8-second loop")
                }.foregroundStyle(.white).padding(18)
            }
            .frame(width: 486, height: 166).clipShape(RoundedRectangle(cornerRadius: 14))
            .task(id: video.selectedURL) {
                video.poster = nil
                let url = video.selectedURL ?? Bundle.main.url(forResource: "Dusk", withExtension: "mov")
                if let url {
                    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                    generator.appliesPreferredTrackTransform = true
                    generator.maximumSize = CGSize(width: 1000, height: 600)
                    if let frame = try? await generator.image(at: .zero), !Task.isCancelled {
                        video.poster = NSImage(cgImage: frame.image, size: .zero)
                    }
                }
            }
            HStack {
                Button("Choose Video…") { video.pick(gravity: configuration.configuration.scaling) }
                if let desktopVideo {
                    Button("Use Lab Desktop Video") { video.save(desktopVideo, gravity: configuration.configuration.scaling) }
                }
                if video.custom { Button("Reset to Demo") { video.reset() } }
                if video.busy { ProgressView().controlSize(.small) }
            }.disabled(video.busy)
            if let message = video.message { Text(message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Divider()
            Text("Test the lock screen").font(.title2.bold())
            Text("1. In Wallpaper, choose \(target). Keep Show on all Spaces off and note your current picture.")
            Text("2. Select GYAN LockLab in the main wallpaper gallery. Screen Saver → Custom only sets the idle effect.")
            Text("3. Press ⌃⌘Q and check for motion behind the clock on that display. Restore your previous picture in Wallpaper to undo.")
            Text("This changes the system background underneath GYAN Live. Anyone near your locked Mac can see the video. Quitting LockLab leaves the selection in place.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Open Wallpaper Settings") { video.openWallpaper() }.buttonStyle(.borderedProminent)
                Spacer()
                Button("Close") { NSApp.keyWindow?.close() }
            }
        }.fixedSize(horizontal: false, vertical: true).frame(width: 486, alignment: .leading).padding(22)
    }
}
