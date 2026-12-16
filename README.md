<p align="center">
  <img src="Packaging/AppIcon-1024.png" width="100" alt="GYAN Live LockLab icon">
</p>

<h1 align="center">GYAN Live LockLab</h1>

<p align="center">Play a local video behind the macOS lock-screen clock, across one or more displays.</p>

LockLab is an experimental companion to [GYAN Live](https://github.com/GyanxKashyap/GYAN-Live). A Swift menu-bar app lets you choose a movie. A separate wallpaper extension plays it silently on each display where you select LockLab. You can keep the original desktop app running.

> **Experimental, source only.** LockLab uses undocumented macOS wallpaper interfaces that can change with system updates. It changes the underlying macOS wallpaper and can keep video playing while the desktop is unlocked. No installer or notarized release is included.

## Build and run

Use an Apple silicon Mac with macOS 26 or later, the standalone Xcode Command Line Tools in `/Library/Developer/CommandLineTools`, Swift 6.2 or later, a macOS 26 or newer SDK, and Python 3.

```sh
git clone https://github.com/GyanxKashyap/GYAN-Live-LockLab.git
cd GYAN-Live-LockLab
make test
make diagnose
make run
```

`make run` generates the eight-second Dusk demo, builds and locally signs the app and extension, then installs and opens `~/Applications/GYAN Live LockLab.app`. It replaces an existing LockLab build at that path. The original GYAN Live app has its own bundle identifier and installation.

## Try it on your Mac

1. Start with **Dusk** or choose a local MP4, MOV or M4V. Anyone near your locked Mac can see the video.
2. In **System Settings → Wallpaper**, select the display and note its current picture. Leave **Show on all Spaces** off for a single-Space test.
3. Select **GYAN LockLab** in the **main wallpaper gallery**. The Screen Saver picker alone only sets the idle effect.
4. Press **Control–Command–Q** and look for motion behind the clock. Repeat the wallpaper selection for each additional display. They share the same video.
5. For future changes, open **Lock Screen Setup → Choose Video** from the LockLab menu. All configured displays update automatically. Inactive displays pick up the latest choice when they resume.

**To undo**, restore the previous picture on each display and any screen saver you changed. Quitting the app leaves the system selection in place. Choose **Reset to Demo** to remove the saved custom video copy.

## What has been tested

On macOS 27.0.1, manual lock and unlock tests confirmed visible playback on a built-in Retina display, a landscape external monitor and a portrait external monitor together. All 60 automated tests passed. The isolated playback diagnostic covers video decoding, mute, pause and recovery. It cannot verify what appears on a real locked screen.

Long sleep and restart behavior remain unverified. The pre-login screen after a reboot is outside this experiment.

## Project guide

- [Setup, troubleshooting and removal](LockLab/README.md)
- [Local storage and privacy](PRIVACY.md)
- [Swift app](GYANLive/) · [Wallpaper provider](LockLab/Provider/) · [Tests](GYANLiveTests/)

## Credits and rights

Copyright © 2026 Gyan Kashyap. Original GYAN Live and LockLab work is publicly viewable with all rights reserved.

The provider, diagnostic and build scripts include adaptations of [Glimmer](https://github.com/BoneInk/Glimmer/tree/760700026cbec732e141f29b6e2ab813538ebc95/Extensions/GlimmerWallpaperExtension) and [Phosphene](https://github.com/kageroumado/phosphene). Their MIT licenses and notices are preserved in [Glimmer license](LockLab/LICENSE), [Phosphene license](LockLab/Provider/ThirdParty/Phosphene-LICENSE.txt) and [third-party notices](LockLab/Provider/ThirdParty/NOTICE.md).
