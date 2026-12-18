# Release v4.0 — Desktop GIF

> **A simpler, redesigned interface — profiles that theme your Mac — and a prettier installer.**

There is no history of version due to a change of account.

v4 rethinks the interface around one idea: pick which profile shows on each screen, and the rest follows. A profile can now drive the **macOS system appearance** — light/dark, accent color, and (on macOS 26) the icon style — automatically on a single display. Desktop GIF also gets a **new app icon** and a cleaner drag-to-install **DMG**.

---

## What's new

### Redesigned, simpler interface
- **Profiles tab decluttered** — each profile is now a compact row (name, status badges, quick actions: rename, duplicate, share) with secondary actions tucked into a ••• menu.
- **One-click screen assignment** — pick the profile for each display from a dropdown. Scheduling is now opt-in behind a *Schedule…* button instead of always present.
- **Automatic theming on a single display** — the profile you show drives the macOS appearance with nothing to configure; designating a *principal* profile is only needed with multiple displays.
- **Unified GIFs tab** — *GIFs* and *Groups* are now sub-tabs under one *GIFs* tab, sharing a single profile selector at the top. Double-click a profile in *Profiles* to start editing it.
- **Minimal menu bar** — the menu bar icon now holds just *Settings* and *Quit*; everything else moved into Settings.
- **New app icon**, and a refreshed set of bundled presets (Basic, Pink, Blue, City).

### Per-profile system appearance
- A profile can drive the macOS system appearance. On a **single display** this is automatic — the profile you show themes the system. With **several displays**, designate one profile as **principal** (from its ••• menu in the *Profiles* tab).
- Set, per profile, any combination of:
  - **Light / Dark**
  - **Accent color** (the eight macOS presets)
  - **Icon style** — macOS 26 (Tahoe) “icon & widget style”; the control is hidden on earlier macOS.
- Every field is optional: a profile with no appearance set leaves your system untouched. Existing profiles are migrated automatically (schema v5) and change nothing.
- **Applied on next login / restart.** macOS does not allow a third-party app to push these changes live, so Desktop GIF writes the values and they take effect the next time you log in. The Settings popover states this clearly.

### Prettier installer (DMG)
- A new `scripts/build-dmg.sh` produces a styled disk image with a **drag-to-Applications** alias, a fixed window with the toolbar hidden, and tidy icon placement — built with Apple tools only (`hdiutil` + Finder), no third-party dependencies.
- Optional `background.png` and `VolumeIcon.icns` (in `scripts/dmg/`) further customize the window and volume icon.

---

## Carried over from v3.x

- **Profiles** — complete desktops (GIFs + groups + wallpaper); create, duplicate, rename, delete.
- **Per-screen assignment with time scheduling** — non-overlapping daily ranges, midnight-crossing supported.
- **Per-profile wallpaper**, captured and restored.
- **GIF transforms** — 90° rotation steps + horizontal/vertical mirror.
- **Share & import profiles** — `.desktopgifprofile` files via the system share sheet.
- **Importable presets**, **groups**, **per-GIF speed**, **drag/resize/lock/hide**.
- **Low memory footprint** — frames decoded to display size; hidden GIFs release frames.
- Minimal menu bar, no Dock icon (`LSUIElement`).

---

## Requirements

- **macOS Sonoma 14.6 or later** (the **icon style** control additionally requires **macOS 26**).
- Apple Silicon or Intel.

---

## Installation

1. Download `DesktopGIF.dmg` below.
2. Open the DMG and drag **Desktop GIF.app** onto the **Applications** alias.
3. Launch the app — the app is unsigned, so approve the Gatekeeper prompt on first open (right-click → *Open* if needed).

> Upgrading from v3.x? Just replace the app. Your profiles are migrated automatically.

---

## Known limitations

- **Appearance changes apply on next login / restart**, not live — a macOS limitation for non–System-Settings apps. This is by design and stated in the UI.
- The **icon style** is only available on macOS 26; the picker exposes the confirmed automatic styles (Tinted / Transparent).
- The DMG is **not signed or notarized** (that requires a paid Apple Developer account), so Gatekeeper warns on first launch.
- A DMG background must be a **static** image — an animated GIF will only show its first frame.
- Carried-over v3 limits still apply (large GIFs use RAM while visible; rotation limited to 90° steps; no WebP/APNG; wallpaper restore is file-based only).

---

*Made by Gigi ✦*
