# GYAN Live LockLab

Experimental build for Apple silicon with a minimum target of macOS 26. Verified on macOS 27.0.1 that the separate menu-bar app launches, the extension registers, and GYAN LockLab appears in both macOS pickers. Manual lock testing confirmed visible video on the built-in Retina display, a landscape monitor and a portrait monitor together. The extension submitted frames for all three displays during lock and again after unlock. A reboot and long sleep remain untested.

## Try it

1. Open GYAN Live LockLab from your personal Applications folder. Leave Dusk selected for the first test, or use Choose Video for a local MP4, MOV or M4V. Anyone looking at the locked Mac may see it.
2. In System Settings → Wallpaper, select the target display at the top, such as Built-in Retina Display. Leave Show on all Spaces off for a single-screen test. Note the original image and screen saver.
3. Scroll to GYAN LockLab in the main wallpaper gallery and select its tile. This replaces the system wallpaper underneath GYAN Live for that display and Space. Choosing only Screen Saver → Custom sets the idle effect. On this Mac a manual lock kept the desktop image when only the screen saver was selected.
4. Press Control–Command–Q and check for motion behind the clock on the selected screen. Check again after waking. For additional monitors, repeat steps 2–4 for each one. The pre-login screen after reboot is outside this experiment.
5. After setup, open **Lock Screen Setup → Choose Video** in LockLab. Saving a movie or resetting to Dusk updates every display already using LockLab. A paused display catches up when it becomes active. The separate GYAN Live desktop picker has its own selection.
6. To undo, reselect the previous picture on that display. Restore any screen saver you changed separately. Quitting the app leaves the macOS selection active. To uninstall, switch back, reset the demo, quit LockLab and remove only GYAN Live LockLab.app.

## Automatic refresh

The provider watches the user’s staging folder for changes to the selection file. A save atomically replaces that file. The provider validates the choice and starts a muted replacement player for each active display. Each display switches when the first frame is available and keeps its macOS wallpaper context. Repeated choices discard unfinished replacements. The extension also checks the latest selection on host updates and wake.

Run \`make diagnose\` to exercise three sandboxed players with generated media, including a portrait surface, a paused player, rapid saves and reset. For a visual check, choose two different movies in succession and lock after each change.

## Isolation

The host uses com.gyan.GYANLiveLockLab and the provider uses com.gyan.GYANLiveLockLab.wallpaper. Both are sandboxed, locally signed and have no network entitlement. There is no login-item control and desktop choices do not automatically restore on launch. Using Choose Lab Desktop is optional and would put another desktop surface on screen. The extension uses one video across displays. It follows macOS activity and sleep notifications independently of the desktop menu's controls. The Copy and Reset actions use a private folder under `/Users/Shared/GYANLiveLockLab/<uid>/` with a read-only sandbox exception for the provider and a read-write exception for the host. The original source file remains untouched.

## Build

Run `make test`, `make diagnose` and `make bundle` from this clone with the standalone Command Line Tools selected via `DEVELOPER_DIR=/Library/Developer/CommandLineTools`. The Makefile targets only the experimental app in ~/Applications. Test and signing artifacts are under ~/Library/Developer/GYANLiveLockLab. The embedded provider uses undocumented Apple interfaces which may change with OS updates. See the [project overview](../README.md) for requirements.

## Credits

The video provider, isolated diagnostic and build script are adapted from [Glimmer](https://github.com/BoneInk/Glimmer/tree/760700026cbec732e141f29b6e2ab813538ebc95/Extensions/GlimmerWallpaperExtension) at 760700026cbec732e141f29b6e2ab813538ebc95, including [Phosphene](https://github.com/kageroumado/phosphene) interfaces. This experiment needs a system-hosted renderer for the lock screen. The MIT sources let us test the provider in isolation without writing the system wallpaper database. Web, scene, network and display-sleep assertion features were excluded. See [Glimmer license](LICENSE) and [Phosphene notices](Provider/ThirdParty/NOTICE.md). Both licenses are bundled in the extension. The generated Dusk sample comes from scripts/Dusk.swift.
