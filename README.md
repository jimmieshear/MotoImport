<img src="Resources/AppIcon-preview.png" alt="Moto Import icon" width="128" align="left">

# Moto Import

A macOS droplet app that sorts, renames and moves footage off a camera card.
Replaces `moveAllFiles.py` and `rename_all_files.py`.

<br clear="left">

Drag a folder or camera card onto the app and every file lands in the right
destination named `2026-06-23_09-59-28.insv`.

## Quick start

```sh
./build.sh          # builds ../MotoImport.app
./run-tests.sh      # logic + UI smoke tests, all in /tmp — touches nothing real
open ../MotoImport.app
```

Then either **drag a folder onto the app icon**, or double-click the app and use
**Import Folder…**. Tick **Dry run** first to see what would happen without
moving anything.

Requirements: macOS 12+ and the Command Line Tools (`xcode-select --install`).
No Xcode, no package manager, no dependencies.

## Building

```sh
cd MotoImport
./build.sh          # builds ../MotoImport.app
./build.sh ~/dst    # or pass an output directory
./run-tests.sh      # exercises the naming/routing logic in /tmp, touches nothing real
```

`build.sh` compiles `Sources/*.swift` with `swiftc` straight into an app bundle,
copies in `Info.plist` and the icon, ad-hoc signs it, and registers it with
Launch Services so the Finder recognises the droplet. Only the Command Line
Tools are needed — no Xcode.

## Using it

**As a droplet:** drag a folder (or a whole camera card) onto `MotoImport.app`.
It sorts, renames and moves everything, then leaves the window open with the log.

**By hand:** double-click the app.

- **Import Folder…** — same as dropping a folder on the icon.
- **Rename Only…** — renames in place, moves nothing. This is the mode for fixing up
  files like `LRV_20260623_095928_01_001.lrv`; anything already named
  `2015-02-23_19-02-09.mp4` is left alone.
- **Destinations…** (also ⌘,) — change where files go. See below.
- **Open Destinations** — opens both destination folders in the Finder.
- **Dry run** — check this first to see exactly what would happen. Nothing is moved
  or renamed while it is on.

Every run is also appended to `~/Library/Logs/MotoImport.log`.

## Destinations

The defaults are `/Volumes/Motorcycle/Insta360` and `/Volumes/Motorcycle/Helmet`.
**Destinations…** lets you point either one anywhere — another folder on the NAS, an
external drive, or somewhere in your home folder. Type a path or use **Choose…**.

- Paths are tidied as you enter them: `~` is expanded and trailing slashes dropped.
- Emptying a field puts that one back to its default; **Restore Defaults** resets both.
- Each row shows whether its volume is mounted right now.
- Folders that do not exist yet are created on the first import.
- Settings are stored in `com.jimmy.MotoImport` and take effect immediately, including
  for droplet runs. A running import keeps the destinations it started with, so
  changing them mid-job cannot split one import across two folders.

Mounting adapts to whatever you configure. For each destination on a volume that is
not mounted, the app will:

1. remount a **network share** from its saved connection — silently via the keychain
   first, then handing it to the Finder for the normal password prompt;
2. remount a **local disk** by volume name via `diskutil`.

Share URLs are relearned from the live mount on every successful run, so they stay
correct if the NAS address changes. Destinations outside `/Volumes` need no mounting.

## What goes where

| Source | Destination |
|---|---|
| Volume named `Insta360*`, or a folder containing `.lrv`/`.insv`/`.insp` | Insta360 destination |
| `.insv` `.insp` `.lrv` `.dng` from anywhere | Insta360 destination |
| Everything else (`.mp4`, `.mov`, other types) | Helmet destination |

## Naming

Everything lands as `2008-01-05_09-06-16.ext`. The timestamp comes from, in order:

1. **The filename**, when it already contains one — `VID_20260623_095928_00_001.insv`
   becomes `2026-06-23_09-59-28.insv`. This is a straight digit reshuffle, so the
   camera's local time is preserved exactly and never shifted by a time zone.
2. **The file's creation date**, otherwise (same as `st_birthtime` in the old script).

Left alone:

- Names that already start with `2015-02-23_19-02-09`.
- Older `01262016_095002Caution.mp4` names — they carry a date and a hand-written
  label worth keeping.
- Non-media files (`.txt`, `.gpx`, `.pdf`). They still get moved, but a timestamp is
  useless on a document so they keep their names.

## Safety

- Nothing is ever overwritten. A name collision gets `-1`, `-2`, and so on.
- A file already at the destination with the same name **and** the same size is
  treated as a re-import: it is left on the card and reported as a duplicate.
- Dropping `Insta360` or `Helmet` itself on the app is refused, so files can never be
  shuffled on top of themselves.
- Camera housekeeping stays on the card: hidden files, `.list`, `.SUCC`,
  `.thumb440x696`, and the `.pb` sidecars. Your existing Insta360 folder has no `.pb`
  files, which is why they are skipped — remove `"pb"` from `clutterExtensions` in
  `Sources/Config.swift` if you ever want them.

## Layout

| File | Purpose |
|---|---|
| `Sources/Config.swift` | Paths, extension lists, routing rules |
| `Sources/FileNaming.swift` | Timestamp parsing and formatting |
| `Sources/VolumeMounter.swift` | Mounting destination volumes |
| `Sources/Importer.swift` | The walk / rename / move engine |
| `Sources/SettingsWindow.swift` | The Destinations window |
| `Sources/MainWindow.swift` | Window, drop zone, log |
| `Sources/AppDelegate.swift` | Droplet entry point, menu bar |
| `Tests/main.swift` | Logic tests |
| `Tests/UISmoke/main.swift` | Builds both windows and inspects the view hierarchy |

## Icon

<img src="Resources/AppIcon-preview.png" alt="Moto Import icon" width="192">

`./make-icon.sh` regenerates `Resources/AppIcon.icns` from `../image.jpg`, then
`./build.sh` copies it into the bundle. It calls the shared `iconforge` tool
(`~/Developer/iconforge`, installed as `~/bin/iconforge`) with this icon's recipe:
remap the near-black flat art onto a slate plate with a bright silver helmet, keep
the camera lens blue, and shape it with the system-measured corner geometry.

To restyle the icon, edit the colour flags in `make-icon.sh` and re-run it —
`Resources/AppIcon-preview.png` is written alongside for checking the result.
