import AppKit
import Darwin
import ExtensionFoundation
import Foundation
import ObjectiveC

private func GWLoadRuntime() -> Bool {
    dlopen("/System/Library/PrivateFrameworks/WallpaperExtensionKit.framework/WallpaperExtensionKit", RTLD_NOW | RTLD_LOCAL) != nil
}

#if !GW_DIAGNOSTIC_ENTRY
@main
#endif
final class GWNativeExtension: NSObject, AppExtension {
    override required init() {
        super.init()
        GWLog("experimental native wallpaper starting uid=\(getuid()) build=\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") ?? "unknown") privateRuntime=\(GWLoadRuntime())")
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(GWBundleID + ".started"), object: nil, userInfo: nil, deliverImmediately: true)
    }
    var configuration: some AppExtensionConfiguration { GWExtensionConfiguration() }
}

#if GW_DIAGNOSTIC_ENTRY
@main
struct GWExtensionDiagnostics {
    @MainActor static func main() {
        let args = CommandLine.arguments
        if args.contains("--refresh-probe") {
            _ = GWLoadRuntime()
            _ = NSApplication.shared
            do {
                try GWRefreshProbe.run()
                printJSON(["automaticRefresh": true, "surfaces": 3, "systemWallpaperModified": false])
                exit(0)
            } catch {
                printJSON(["automaticRefresh": false, "reason": error.localizedDescription])
                exit(1)
            }
        }
        if args.contains("--runtime-probe") {
            let loaded = GWLoadRuntime()
            let names = ["WallpaperIDXPC", "WallpaperCreationRequestXPC", "WallpaperRemoteContextXPC", "WallpaperSnapshotXPC", "WallpaperSettingsViewModelsXPC"]
            var layouts: [String: Any] = [:]
            for name in names {
                if let cls = objc_getClass(name) as? AnyClass {
                    var count: UInt32 = 0
                    let list = class_copyIvarList(cls, &count)
                    defer { free(list) }
                    var ivars: [String: Int] = [:]
                    for i in 0..<Int(count) {
                        if let ivar = list?[i], let name = ivar_getName(ivar) { ivars[String(cString: name)] = ivar_getOffset(ivar) }
                    }
                    layouts[name] = ["size": class_getInstanceSize(cls), "ivars": ivars]
                }
            }
            let settings = GWSettingsResponse()
            let result: [String: Any] = ["privateFrameworkLoaded": loaded, "uid": getuid(), "sandboxActive": GWSandboxIsActive(), "classes": layouts,
                                        "settingsObjectCreated": settings != nil,
                                        "settingsSecureRoundTrip": settings.map { GWRoundTripObject($0) } ?? false,
                                        "systemWallpaperModified": false]
            printJSON(result)
            exit(loaded && layouts.count == names.count && settings != nil ? 0 : 1)
        }
        if let index = args.firstIndex(of: "--validate-staged-config"), args.count > index + 1 {
            do {
                _ = try GWConfiguration.load(directory: URL(fileURLWithPath: args[index + 1], isDirectory: true), isolatedProbe: true)
                printJSON(["configurationValid": true, "sandboxActive": GWSandboxIsActive()])
                exit(0)
            } catch {
                printJSON(["configurationValid": false, "reason": error.localizedDescription, "sandboxActive": GWSandboxIsActive()])
                exit(1)
            }
        }
        if let index = args.firstIndex(of: "--isolated-video-probe"), args.count > index + 1 {
            _ = GWLoadRuntime()
            _ = NSApplication.shared
            do {
                let directory = URL(fileURLWithPath: args[index + 1], isDirectory: true)
                let (config, url) = try args[index + 1] == "--demo" ? GWConfiguration.load() : GWConfiguration.load(directory: directory, isolatedProbe: true)
                struct ProbeRequest {
                    let size = CGSize(width: 640, height: 360)
                    let scaleFactor: CGFloat = 1
                    let isPreview = false
                    let presentationMode = "locked"
                    let activityState = "active"
                }
                let surface = try GWVideoSurface(config: config, video: url, request: GWRequest(ProbeRequest()))
                var started = false
                let cleanup = GWInstallDiagnosticSurface(surface, request: GWRequest(ProbeRequest()), directory: args[index + 1] == "--demo" ? GWConfiguration.directory : directory) { started = $0 }
                defer { cleanup() }
                let deadline = Date().addingTimeInterval(7)
                while Date() < deadline && (!started || surface.frameCount < 8 || surface.sampledSignatures.count < 2) {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                }
                let response = createRemoteContextXPC(contextId: surface.context.contextId)
                let snapshot = surface.lastBuffer.flatMap(GWSnapshot)
                let snapshotTransport = snapshot.map { GWXPCObjectRoundTrip($0, 3) } ?? false
                let contextTransport = response.map { GWXPCObjectRoundTrip($0, 3) } ?? false
                struct PausedRequest { let size = CGSize(width: 640, height: 360); let isPreview = false; let presentationMode = "default"; let activityState = "inactive" }
                surface.update(GWRequest(PausedRequest()))
                let pausedCount = surface.frameCount
                RunLoop.main.run(until: Date().addingTimeInterval(0.15))
                let paused = surface.player.rate == 0 && surface.frameCount == pausedCount && surface.lastBuffer != nil
                surface.update(GWRequest(ProbeRequest()))
                let resumeDeadline = Date().addingTimeInterval(1)
                while Date() < resumeDeadline && surface.frameCount < pausedCount + 2 {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                }
                let resumed = surface.frameCount >= pausedCount + 2
                // Deliver the same workspace events as a real sleep. Invalidate
                // decoder/compositor resources to exercise long-sleep recovery
                // without putting the user's computer to sleep.
                let contextID = surface.context.contextId
                let workspace = NSWorkspace.shared.notificationCenter
                workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
                let sleepCount = surface.frameCount
                RunLoop.main.run(until: Date().addingTimeInterval(0.2))
                let sleepPaused = surface.player.rate == 0 && surface.frameCount == sleepCount && surface.lastBuffer != nil
                surface.layer.sampleBufferRenderer.flush(removingDisplayedImage: true)
                surface.player.removeAllItems()
                surface.update(GWRequest(PausedRequest()))
                workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
                workspace.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
                let inactiveWakeHeld = surface.player.rate == 0 && surface.lastBuffer != nil
                    && surface.root.sublayers?.first?.contents != nil
                surface.update(GWRequest(ProbeRequest()))
                let wakeCount = surface.frameCount
                let wakeDeadline = Date().addingTimeInterval(7)
                while Date() < wakeDeadline && surface.frameCount < wakeCount + 3 {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                }
                let wakeRecovered = surface.frameCount >= wakeCount + 3 && surface.context.contextId == contextID
                // A decoder can also stop delivering frames without a sleep
                // event or a failed AVPlayerItem status. It must self-recover.
                surface.player.pause()
                let stalledCount = surface.frameCount
                let stallDeadline = Date().addingTimeInterval(7)
                while Date() < stallDeadline && surface.frameCount < stalledCount + 3 {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                }
                let stallRecovered = surface.frameCount >= stalledCount + 3
                var result: [String: Any] = ["started": started, "activeLockScreenRegistryStartup": started,
                    "remoteContextIDNonzero": surface.context.contextId != 0,
                    "remoteContextSecureRoundTrip": response.map { GWRoundTripObject($0) } ?? false,
                    "decodedFramesEnqueued": surface.frameCount, "differentFrameSignatures": surface.sampledSignatures.count,
                    "sampleRendererStatus": surface.layer.sampleBufferRenderer.status.rawValue,
                    "desktopModePausesWithoutFrameLoop": paused, "previewOrLockedModeResumes": resumed,
                    "workspaceSleepPausesVideo": sleepPaused, "inactiveWakeHoldsBackingImage": inactiveWakeHeld,
                    "wakeRebuildsLostDecoderInSameContext": wakeRecovered, "stalledDecoderRecovers": stallRecovered,
                    "muted": surface.player.isMuted, "volume": surface.player.volume,
                    "uid": getuid(), "sandboxActive": GWSandboxIsActive(),
                    "snapshotObjectCreated": snapshot != nil,
                    "snapshotXPCTransportRoundTrip": snapshotTransport,
                    "remoteContextXPCTransportRoundTrip": contextTransport,
                    "snapshotArchiveLimit": "Uses anonymous local NSXPC transport/NSXPCCoder, not NSKeyedArchiver",
                    "systemWallpaperModified": false,
                    "scope": "Isolated playback and sample-layer submission only. Confirm lock-screen visibility separately."]
                var success = started && surface.frameCount >= 8 && surface.sampledSignatures.count >= 2 && response != nil
                    && surface.player.isMuted && !surface.player.preventsDisplaySleepDuringVideoPlayback && snapshotTransport && contextTransport && GWSandboxIsActive() && paused && resumed
                    && sleepPaused && inactiveWakeHeld && wakeRecovered && stallRecovered
                surface.stop()
                let released = surface.player.currentItem == nil && surface.player.rate == 0 && surface.context.layer == nil && surface.lastBuffer == nil
                result["stopReleasesPlayerContextAndBuffer"] = released
                success = success && released
                printJSON(result)
                exit(success ? 0 : 1)
            } catch {
                printJSON(["error": error.localizedDescription, "systemWallpaperModified": false])
                exit(1)
            }
        }
        fputs("Diagnostic helper requires --refresh-probe, --runtime-probe, --validate-staged-config or --isolated-video-probe\n", stderr)
        exit(2)
    }
    private static func printJSON(_ value: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]),
           let string = String(data: data, encoding: .utf8) { print(string) }
    }

}
#endif
