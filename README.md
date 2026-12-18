# Desktop GIF

> Display animated GIFs directly on your macOS desktop — no clutter, no borders, just your GIFs living on the wallpaper.

![macOS](https://img.shields.io/badge/macOS-14.6%2B-blue?logo=apple)
![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange?logo=swift)
![License](https://img.shields.io/badge/license-GPL--v2-green)
![Dependencies](https://img.shields.io/badge/dependencies-none-brightgreen)

---

## Installation

### Download (recommended)

1. Go to the [Releases](../../releases) page.
2. Download the latest `DesktopGIF.dmg`.
3. Open the DMG, drag **Desktop GIF.app** to `/Applications`.
4. On first launch, macOS will probably refuse, saying it cannot verify the app. To allow it : 

- Open the Apple menu, then **System Settings**, then **Privacy & Security** in the sidebar.
- Scroll down to the **Security** section.
- Click **Open Anyway** next to the message about NowPlayingGlass. (The button only shows for about an hour after you tried to open the app: if it is missing, try to open the app again first.)
- Enter your Mac password, then click **OK**.

### Build from source

```bash
git clone https://github.com/robespierreprime/DesktopGIF.git
cd DesktopGIF
open DesktopGif.xcodeproj
```

Select the `DesktopGif` scheme, choose **My Mac** as destination, then **Product → Run** (⌘R) or **Product → Archive** to produce a release build.

> **Presets** are bundled as a folder reference (`Presets/`). When adding them in Xcode, use **Create folder references** so the directory structure is preserved — a flattened copy supports only a single preset.

### Packaging a DMG

```bash
scripts/build-dmg.sh
```

Builds the Release configuration (unsigned) and produces a styled `dist/DesktopGIF.dmg` with a drag-to-**Applications** layout — Apple tools only (`hdiutil` + Finder), no dependencies. Drop a `background.png` / `VolumeIcon.icns` into `scripts/dmg/` to customize the window and volume icon. The app is **not** signed or notarized (that needs a paid Apple Developer account), so Gatekeeper warns on first launch.

---

## Features

- **Profiles** — a profile is a complete desktop setup: its GIFs, its groups, and one wallpaper. Create, duplicate, rename, and delete profiles from the *Profiles* tab.
- **Per-screen assignment, scheduling optional** — in *Settings ▸ Profiles ▸ Screens*, pick the profile to show on each display from a simple dropdown (changing it is one click). Need more? Click *Schedule…* to show several profiles per screen by time of day (non-overlapping ranges, midnight-crossing supported). The active profile's GIFs and wallpaper are shown automatically; outside any range the screen is left untouched.
- **Per-profile wallpaper** — each profile can set its own desktop wallpaper, applied while it's the active profile on its screen. The wallpaper that was set before is captured and restored when the profile is unassigned or on quit. Reading uses the modern macOS wallpaper store for reliable capture and restore.
- **Per-profile system appearance** — a profile can drive the macOS appearance: light/dark, accent color, and (on macOS 26) the icon style. **On a single display this is automatic** — the profile you show themes the system; with several displays you designate one profile as *principal*. Every field is optional; a profile with none set leaves your system untouched. Applied on next login/restart — macOS does not let a third-party app apply these live.
- **GIF transforms** — rotate a GIF in 90° steps and mirror it horizontally or vertically, applied live.
- **Playback speed** — per-GIF speed multiplier from 0.25× to 4×, adjusted live without reloading frames.
- **Drag, resize, lock & hide** — move and resize any GIF directly on the desktop (resize handle in the bottom-right corner); lock a GIF in place or hide it without removing it.
- **Importable presets** — start from a ready-made preset: bundled, read-only profiles you import as an editable copy in one click. Positions and sizes are scaled to a screen resolution you choose.
- **Share & import profiles** — export a profile to a single `.desktopgifprofile` file and share it (e.g. by email); import a shared file from the app, or open one directly from Finder/Mail. On import you choose which screen to scale the layout to.
- **Groups** — organise a profile's GIFs into named groups and toggle visibility or lock for the whole group at once.
- **Low memory footprint** — frames are decoded down to the on-screen display size and cached; hidden GIFs release their frames.
- **Welcome guide** — a short guide on first launch, replayable any time from Settings → General.
- **Minimal menu bar** — lives in the menu bar (`LSUIElement`), no Dock icon; the menu holds just *Settings* and *Quit* — everything is configured in Settings. The *GIFs* and *Groups* editors are sub-tabs under one *GIFs* tab with a single profile selector.
- **Zero dependencies** — built with SwiftUI, AppKit, ImageIO, and CoreGraphics only (profile archives use `NSFileCoordinator` + `ditto`, no third-party libraries).
- **Persistent state** — one JSON file per profile plus an index under `~/Library/Application Support/DesktopGIF/`. State is schema-versioned and migrated automatically from older versions.

---

## Requirements

| Requirement | Minimum |
|---|---|
| **macOS** | **Sonoma 14.6** |
| **Chip** | Apple Silicon or Intel (Universal Binary) |
| **Xcode** | 15.0+ (to build from source) |
| **Swift** | 5.9+ |

> **Why macOS 14 (Sonoma)?**
> The app relies on `MenuBarExtra` (introduced in macOS 13) and several SwiftUI APIs — notably `onChange(of:initial:_:)` with two-parameter closure syntax and `@Observable`-adjacent patterns — that require macOS 14. `SMAppService` for Launch at Login also requires macOS 13+.

---

## Usage

After launch, a paintbrush icon appears in the menu bar. On first run a short welcome guide opens automatically. The menu bar icon holds just **Settings** (⌘,) and **Quit** — everything is configured in Settings.

- **Assign a profile to a screen** — Settings → *Profiles* → *Screens*: pick the profile to show on each display from the dropdown (or *None*). Changing it is a single click.
- **Schedule profiles per screen** — in the same *Screens* section, click *Schedule…* on a display to show several profiles by daily time range (ranges may not overlap); click *Use one profile* to go back to a single profile.
- **Choose the profile you're editing** — Settings → *GIFs*: the profile picker at the top sets which profile the *GIFs* and *Groups* sub-tabs act on. You can also double-click a profile in the *Profiles* tab.
- **Add a GIF** — Settings → *GIFs* → *Add a GIF…*, then drag, resize, rotate or mirror it on the desktop and adjust its playback speed.
- **System appearance** — on a single display the profile you show themes macOS automatically; with several displays, set a profile as principal from its ••• menu in *Profiles*. Edit a profile's appearance from the same ••• menu.
- **Import** — Settings → *Profiles* → *Import…* opens a window with two tabs (from a preset, or from a shared file), and a picker to choose the screen to scale the layout to.
- **Share a profile** — Settings → *Profiles* → the share button on a profile exports it and opens the system share sheet (Mail, AirDrop, …). The recipient picks their own target screen on import.
- **Settings** — ⌘, opens the Settings window:
  - **GIFs** — a profile picker plus *GIFs* / *Groups* sub-tabs: visibility, lock, rotation, mirror, playback speed, remove; create groups and batch visibility/lock.
  - **Profiles** — create/import/duplicate/rename/delete profiles, set wallpapers and appearance, assign and schedule profiles per screen.
  - **General** — launch at login, duplicate-rename option, restore wallpapers on quit, replay the welcome guide.
- **Right-click** any GIF on the desktop for a quick context menu.

---

## Project structure

```
DesktopGIF/
├── App/
│   └── DesktopGIFApp.swift        # @main, MenuBarExtra + Settings scene, first-run welcome, AppDelegate
├── Models/
│   ├── GIFItem.swift              # Per-GIF model (Codable); screen-relative position, transforms
│   ├── GIFGroup.swift             # Group model + shared time-range helper
│   ├── GIFProfile.swift           # Profile = GIFs + groups + wallpaper + appearance (Codable, schema-versioned)
│   └── ProfileAppearance.swift    # Optional per-profile system appearance (light/dark, accent, icon style)
├── State/
│   └── AppState.swift             # Single source of truth; assignments, scheduling, appearance, import/export, welcome
├── Services/
│   └── AppearanceController.swift # Writes the system-appearance keys (NSGlobalDomain); takes effect on next login
├── Persistence/
│   ├── PersistenceManager.swift   # Per-profile JSON, migration, preset install, profile archive (zip/ditto)
│   ├── ProfileIndex.swift         # Profile order + screen→profile timed assignments
│   └── WallpaperStore.swift       # Reliable current-wallpaper read from the modern store
├── DesktopWindows/
│   ├── GIFWindowController.swift  # Borderless NSWindow, drag & resize
│   └── DesktopWindowManager.swift
├── GIFRenderer/
│   └── GIFRendererView.swift      # Downsampled, cached frame-by-frame ImageIO playback
└── Views/
    ├── MenuBarView.swift
    └── SettingsView.swift
```

---

## License

GPL-v2 — see [LICENSE](LICENSE)
