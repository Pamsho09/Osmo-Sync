# Osmo Sync

A macOS app that **automatically uploads** the videos (and photos) from a **DJI
Osmo Pocket 4** to a destination folder (local or server/NAS) as soon as you
connect the camera over USB.

- 🔌 **Automatic detection** — the app reacts on its own when the camera mounts.
- 📊 **Progress bar** + live log while copying.
- 📁 **Configurable destination** — a local folder or a mounted server volume.
- 🗑️ **Copy or move** — optionally delete from the camera after copying.
- 🗓️ Organizes into date folders (`YYYY-MM-DD`); includes videos and photos.
- 🧠 **Idempotent** — never re-copies what's already at the destination (size check).
- 🍎 Native app (SwiftUI/AppKit), lives in the **menu bar**, no dependencies.

## Build

```bash
cd ~/Documents/osmo-sync/app
./build.sh
```

Produces `app/build/Osmo Sync.app`.

## Install & run

```bash
# Move to Applications (recommended)
cp -R "app/build/Osmo Sync.app" /Applications/
open "/Applications/Osmo Sync.app"
```

- A **camera icon** 📷 appears in the menu bar.
- Menu: **Open** (settings/progress window), **Sync now**, **Start at login**
  (so it launches automatically), **Quit**.
- Open the window and pick the **destination folder** with *Choose…* (a local
  folder or a mounted server volume, e.g. `/Volumes/public/Contenido/Osmo`).
- Tick **"Delete from camera after copying"** to move instead of copy.

When you **connect the Pocket 4**, the app opens the window and starts copying
with the progress bar. A macOS notification is shown when it finishes.

### Auto-start

In the menu-bar menu → **"Start at login"**. The app then stays active in the
background and reacts every time you connect the camera, with no manual launch.

## Permissions (macOS)

The first time it reads the card, macOS may ask for permission to access
**removable volumes** — accept it. If copying to a server, mount the share in
Finder first (it will appear under `/Volumes/...`).

## Logs

```bash
tail -f ~/Library/Logs/osmo-sync.log
```

## How it works

- The app listens for `NSWorkspace.didMountNotification`. When a volume mounts it
  checks whether it's the camera (a name containing *Pocket/Osmo/DJI*, or a `DCIM`
  folder with `DJI_*` files) and, if so, syncs.
- It copies file by file with a byte-level progress bar, skipping anything that
  already exists (same size). Each file is written to a temporary `.part` file and
  renamed on success, so an interrupted copy never leaves a partial under the final
  name. In *move* mode the source is deleted only after a successful copy.
- If the destination is an unmounted server volume, it **aborts without deleting
  anything**.

### Layout

```
app/
  Info.plist            # bundle (LSUIElement = menu-bar app)
  build.sh              # compiles and packages Osmo Sync.app
  Sources/
    main.swift          # entry point; supports --sync-once (CLI test)
    AppDelegate.swift   # menu bar, window, mount detection, login item
    ContentView.swift   # UI: destination, options, progress, log
    SyncEngine.swift    # detection + copy with progress (idempotent)
    Settings.swift      # persisted configuration (UserDefaults)
```

## Quick engine test (no GUI)

```bash
"app/build/Osmo Sync.app/Contents/MacOS/OsmoSync" --sync-once
```

Detects the connected camera and syncs once to the configured destination.
