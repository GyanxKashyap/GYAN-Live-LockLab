# LockLab privacy

The app and wallpaper extension run locally in separate sandboxes. Neither requests network access. LockLab has no analytics or upload service.

Choosing a lock video creates a private copy and a small configuration file in `/Users/Shared/GYANLiveLockLab/<uid>/`. The host has a read-write sandbox exception for the staging area. The wallpaper provider has a read-only exception. Both validate file ownership and permissions. Reset to Demo removes the current copy and configuration. Your original movie stays in place.

Anyone near the Mac can see the wallpaper while it is locked. macOS can make wallpaper previews and snapshots. Restore your previous system wallpaper on each display before removing the app. Quitting LockLab alone leaves the extension selected.

The optional desktop controls have separate settings and file access bookmarks or local copies in LockLab’s sandbox. The original GYAN Live installation has its own container.

Playback diagnostics use the macOS unified log. Messages include activity changes, rendering status and errors. Review logs for file names or paths before sharing them.
