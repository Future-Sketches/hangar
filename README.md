<p align="center">
  <img src="docs/assets/icon-256.png" alt="Hangar app icon" width="144" height="144">
</p>

<h1 align="center">Hangar</h1>

<p align="center"><strong>A visual layer for <a href="https://github.com/nikitabobko/AeroSpace">AeroSpace</a>, in your macOS menu bar.</strong></p>

<p align="center"><a href="https://future-sketches.github.io/hangar/">Website</a> · <a href="#install-and-build-from-source">Build from source</a> · <a href="docs/design.md">Design notes</a> · <a href="LICENSE">MIT</a></p>

A macOS menu-bar companion for [AeroSpace](https://github.com/nikitabobko/AeroSpace): live screen map, command palette, visual layout overview, per-monitor setups, safe config editors, `hangar://` automation URLs, and reversible macOS Spaces shortcut handover.

## Credits

Hangar is a companion app for **AeroSpace**, created by **Nikita Bobko** ([github.com/nikitabobko/AeroSpace](https://github.com/nikitabobko/AeroSpace)). All window management, tiling, virtual workspaces, and configuration validation are AeroSpace's work. Hangar only reads state from and sends commands to AeroSpace's CLI and manages targeted edits to `~/.aerospace.toml`. Hangar is an independent project and is not affiliated with or endorsed by the AeroSpace project.

## Screenshots

**Menu-bar map**: every screen, its desktops and the windows on each.

<img src="docs/assets/screenshots/menu-bar.png" alt="Hangar's menu-bar panel showing three screens, their desktops and windows, and layout controls" width="600">

**Overview**: proportional miniatures of every desktop, navigable by keyboard; drag to move or split windows.

<img src="docs/assets/screenshots/overview.png" alt="Hangar's full-screen overview showing three desktops on one monitor with their window layouts" width="900">

**Settings**: startup, window layout behaviour, desktop names, shortcuts, app rules, Logitech and macOS Spaces handover.

<img src="docs/assets/screenshots/settings.png" alt="Hangar's Settings window on the General tab" width="600">

## Why it exists

AeroSpace is intentionally keyboard- and TOML-driven. That works well day to day, but a few things are easier with a small visual layer on top:

- Seeing which windows and desktops live on which monitor at a glance.
- Switching monitor assignments and gaps automatically when plugging or unplugging displays, without hand-editing `~/.aerospace.toml` every time.
- Editing shortcuts, app rules, and desktop names with clash detection, plain-language previews, dry-run checks, and one-click undo.
- Turning off clashing macOS Spaces shortcuts safely and putting them back later without losing unrelated system shortcuts.

## Features

### Menu-bar map
- Displays every connected screen, its desktops (including optional Hangar-only desktop labels), and the windows on each desktop in real spatial arrangement.
- Click to focus a window or desktop; double-click a desktop badge to edit its Hangar label without modifying `~/.aerospace.toml`; drag window chips between desktops or across monitors; adjust layout actions (tiles orientation, accordion/tabs, float, balance sizes, flatten splits) from the bar.
- Clear AeroSpace health states: distinguishes not installed (Homebrew install command with Copy button, GitHub link, Check again), installed but not running (Open AeroSpace with automatic refresh on launch), running but not responding (Restart AeroSpace after confirmation), and unsupported version (read-only notice naming the minimum version).
- Stays idle with zero background CLI polling while the popover is closed; updates through a single `aerospace subscribe` stream when open.

### Command palette
- Global shortcut (default `⌃⌥⌘P`, automatically picks a free fallback key if taken by an AeroSpace binding) opens a keyboard search box from any app.
- Groups actions into Recent, Desktops, Windows, Layout, Setups, and Hangar commands, showing the bound AeroSpace key alongside each row and matching Hangar desktop labels (e.g. "go to mail" or "send to notes").

### Overview and layout editor
- Hold a global shortcut (default `⌃⌥⌘O`) to peek across every connected monitor, or quick-tap to keep Overview open.
- Full keyboard navigation: arrow keys move the selection ring across desktop cards on all screens by geometry, Tab switches screens, digits `1`–`9` jump directly, typing letters filters/jumps by desktop label or app name, Return or Space opens the selected desktop, and Esc closes.
- Renders proportional miniatures of each desktop's windows (live window bounds on visible desktops, session-cached layouts for visited desktops, schematic previews for unvisited hidden desktops) with opaque floating panes and topmost-only labels when windows overlap.
- Drag windows onto a neighbor's center to swap, onto an outer edge to split/join, or onto another desktop or monitor to move.
- Add, rename, remove empty persistent desktops, double-click badges to edit Hangar-only desktop labels, and move desktops between monitors through the safe config write path.
- **Desktop-switch indicator (on by default, toggle in Settings → General):** briefly shows a non-activating, click-through HUD near the bottom of the screen displaying that screen's desktops in order (current highlighted), the desktop's number and Hangar label, and its app icons whenever the focused desktop changes from any source; hides while Overview is open and respects Reduce Motion.
- **Overflow auto-balance (on by default, toggle in Settings → General):** after a display settle or desktop window change, checks visible desktops and runs `balance-sizes` once on any desktop where a tiled window extends past a screen edge (logged in diagnostics; never repeated for the same desktop until its windows or display dimensions change).

### Setups per screen arrangement
- Matches the currently connected monitors by hardware identity and switches `[workspace-to-monitor-force-assignment]` and `[gaps]` automatically after display changes settle.
- **Put windows back when a setup returns:** remembers per setup which desktop each window lived on during quiet stable periods and right before display changes; when the setup returns, offers **Put windows back** (default) or moves them automatically (opt-in in Settings → General) with one-step Undo, skipping recently touched desktops and leaving floating/fullscreen windows in place unless explicitly disclosed.
- Saves new screen arrangements in one click, absorbs hand edits made to the managed block, and posts a single macOS notification if an automatic switch is refused because of a config conflict.

### Shortcuts and app-rules editors
- **Shortcuts:** browse AeroSpace bindings by mode in plain English, record new key combinations live, see immediate clash warnings across modes and Hangar hotkeys, and edit only the changed key token while preserving comments and formatting.
- **App rules:** assign running apps to a desktop or "Always floating" (`[[on-window-detected]]`); hand-written rules with extra conditions or multi-command callbacks are shown read-only and preserved verbatim. Optional **Follow ruled apps to their desktop** (off by default globally, with per-rule toggles in Settings → App Rules) switches to a ruled app's desktop only when you just launched or activated it (within ~2 s), never for background windows.

### Logitech Options+ and `hangar://` URLs
- Detects Logi Options+ read-only without reading or modifying its configuration files.
- Lists tailored keystroke and `hangar://` URL mappings for programmable mouse buttons, gestures, and keyboard keys, plus optional global hotkeys for every Hangar action (registered via Carbon `RegisterEventHotKey`, requiring no Accessibility permission).

### macOS Spaces shortcuts handover with revert
- Read-only detection of enabled native macOS Mission Control and Spaces shortcuts in `com.apple.symbolichotkeys` (`AppleSymbolicHotKeys`: Switch to Desktop 1–16, Move left/right a space, Mission Control, Application windows, Show Desktop) and their clashes with every active AeroSpace mode and Hangar hotkey.
- **Hand desktop shortcuts to AeroSpace:** shows a dual-half dry-run preview (which macOS shortcuts will be disabled, which AeroSpace bindings will be added to `[mode.main.binding]`, any skipped existing bindings, and what each key will do in plain words). Adds new AeroSpace bindings through the safe config path (backup, dry-run, live reload, one Undo step), saves a versioned backup of both the original macOS plist values and the added AeroSpace bindings under Application Support, disables only those macOS keys via `CFPreferences`, and activates live via `activateSettings -u` (reporting clearly if logging out and back in is needed). Existing AeroSpace main-mode bindings with different commands are never overwritten. Mission Control / Application windows (`⌃↑`, `⌃↓`) are disabled only when opted in and receive no AeroSpace binding.
- **Upgrade from earlier backups:** if a saved backup disabled macOS shortcuts without adding AeroSpace bindings, Settings → macOS offers a one-click **Add the AeroSpace bindings now** action without needing to restore and redo.
- **Restore macOS shortcuts:** one revert puts back both halves — re-enables the saved macOS shortcuts (keys absent before stay absent; unrelated shortcuts untouched) and removes only the exact AeroSpace bindings Hangar added (one Undo step; bindings or macOS keys changed by hand since are reported and left untouched). Survives app restarts and is also available in the Command Palette and via `hangar://macos-shortcuts/restore`.
- Displays read-only status for macOS's *Displays have separate Spaces* and *Automatically rearrange Spaces* preferences without modifying them.

## Requirements

- macOS 14 (Sonoma) or later
- [AeroSpace](https://github.com/nikitabobko/AeroSpace) installed and running (`aerospace` CLI available on `PATH` or in `/opt/homebrew/bin` / `/usr/local/bin`)
- Swift 6 toolchain (Xcode or Apple Command Line Tools) to build from source

## Install and build from source

```bash
git clone https://github.com/Future-Sketches/hangar.git
cd hangar
scripts/bundle.sh
```

This builds a menu-bar bundle at `build/Hangar.app` (ad-hoc signed unless you set up a local signing identity, below). Copy `build/Hangar.app` to `/Applications` and launch it.

### Keeping Accessibility across rebuilds (optional)

An ad-hoc signature changes on every build, so macOS treats each build as a new app and asks for Accessibility again. To avoid that, sign with a stable self-signed certificate:

1. Keychain Access → Certificate Assistant → **Create a Certificate…**, name it `Hangar Local Signing`, Identity Type *Self Signed Root*, Certificate Type *Code Signing*.
2. Run `scripts/bundle.sh`. It uses the identity named by `HANGAR_DEV_IDENTITY` (default `Hangar Local Signing`) from your login keychain, and falls back to ad-hoc if it isn't found.

To use a dedicated keychain instead, set `HANGAR_DEV_KEYCHAIN` to its path and `HANGAR_DEV_KEYCHAIN_PASS_FILE` to a file containing its password.

To run the read-only health check against your live AeroSpace session without opening the UI or writing any files:

```bash
/Applications/Hangar.app/Contents/MacOS/Hangar --selftest
```

## Permissions

- **Screen Recording:** not required and never requested.
- **Accessibility:** optional. Never requested at launch; offered once inside Overview so Hangar can read exact live window frames across apps. If declined, Hangar falls back to CoreGraphics window bounds.
- **Global shortcuts:** registered with Carbon `RegisterEventHotKey`, which requires no Accessibility or Input Monitoring permission.
- **Notifications:** requested only when an automatic display-change setup switch is refused, so you can see why switching paused.

## Safety model

Hangar is built so your AeroSpace configuration and macOS shortcuts cannot be silently broken:

- **Targeted edits only:** screen setups live inside one clearly marked block at the end of `~/.aerospace.toml` (`# >>> aerospace-companion: managed, do not edit` … `# <<< aerospace-companion`). Hangar never re-serializes your whole TOML file; comments, formatting, unknown keys, and custom rules stay untouched outside explicit Shortcuts, App Rules, or Desktop edits.
- **Backup before every write:** every config change saves a timestamped backup first (up to 20 kept; older ones go to the Trash, never deleted directly).
- **Dry-run validation:** every candidate config write must pass `aerospace reload-config --dry-run --no-gui` before `reload-config --no-gui` runs. If dry-run fails, the original file is restored immediately.
- **Hand-edit protection:** if you edit `~/.aerospace.toml` outside Hangar, Undo refuses to discard your edit, and setup switches import changes inside the managed block instead of overwriting them.
- **One-click undo:** reverts the last Hangar write through the same validated path and never strips the managed block back to a broken pre-adoption state.
- **Version and hang guards:** automatically switches to read-only mode if AeroSpace moves to an unrecognized major version, and pauses writes if the AeroSpace CLI stops answering.
- **macOS shortcuts isolation:** only writes keys inside `com.apple.symbolichotkeys` that you confirm in the dry-run preview, backs up exact pre-change plist values first, leaves absent keys absent on restore, and never overwrites shortcuts you later edited by hand.

## `hangar://` URL scheme

Trigger any Hangar action without binding a hotkey (from Apple Shortcuts, Logi Options+ Smart Actions, Raycast, or `open 'hangar://...'`):

| Category | URLs |
| --- | --- |
| App surfaces | `hangar://overview`, `hangar://palette`, `hangar://shortcuts`, `hangar://tips`, `hangar://undo` |
| Settings | `hangar://settings`, `hangar://settings/general`, `hangar://settings/shortcuts`, `hangar://settings/app-rules`, `hangar://settings/logitech`, `hangar://settings/macos-shortcuts`, `hangar://settings/about` |
| Desktops | `hangar://desktop/<name-or-label>`, `hangar://desktop/next`, `hangar://desktop/prev`, `hangar://desktop/back` |
| Windows | `hangar://send-window/<name-or-label>` |
| Layout | `hangar://layout/tiles`, `hangar://layout/accordion`, `hangar://layout/float`, `hangar://layout/fullscreen`, `hangar://layout/balance`, `hangar://layout/flatten`, `hangar://layout/join-left`, `hangar://layout/join-right`, `hangar://layout/join-up`, `hangar://layout/join-down`, `hangar://layout/swap-left`, `hangar://layout/swap-right`, `hangar://layout/swap-up`, `hangar://layout/swap-down` |
| Setups | `hangar://setup/<name-or-uuid>` |
| macOS shortcuts | `hangar://macos-shortcuts`, `hangar://macos-shortcuts/restore` |

Unknown, malformed, or unsafe URLs do nothing and log one line to Diagnostics.

## Development

All core parsing, safety logic, layout calculations, URL parsing, and macOS shortcut backup/restore live in the pure library target `CompanionCore`; the macOS UI target `Hangar` wraps it.

```bash
# Run the full swift-testing suite (works with Apple Command Line Tools, no full Xcode needed)
scripts/test.sh

# Build the Hangar executable
swift build

# Build the local dev app bundle (ad-hoc, no update checks)
scripts/bundle.sh

# Build a local release bundle with Sparkle.framework, zip, and appcast.xml (never publishes)
scripts/release.sh 0.2.0
```

## Updates and release builds

- **In-app updates (Sparkle 2):** Release builds check `https://github.com/Future-Sketches/hangar/releases/latest/download/appcast.xml` once per day by default, show what's new, and wait for you to click **Install**. You can switch to automatic background installation, turn automatic checks off, or trigger **Check for Updates…** in **Settings → General** (or from the menu-bar panel's `…` menu). Local dev builds from `scripts/bundle.sh` never check for updates.
- **Signing & notarization:** `scripts/release.sh VERSION` signs with ad-hoc signing by default, or with Developer ID + Hardened Runtime + `Resources/Hangar.entitlements` when `HANGAR_SIGN_IDENTITY` is set (plus `notarytool` submission and `stapler staple` when `HANGAR_NOTARY_PROFILE` is also set). Release archives are EdDSA-signed using Sparkle's `sign_update` reading the private key from the macOS Keychain.
- **Homebrew Cask template:** `docs/Casks/hangar.rb` provides a ready-to-use cask template for a future Homebrew tap using the release zip and SHA-256 printed by `scripts/release.sh`.

## Design notes

Design notes: `docs/design.md` (architecture, safe write path, and UI principles).

## Support

Hangar is free and open source. It exists because of AeroSpace — consider [sponsoring its author](https://github.com/sponsors/nikitabobko).

## License

MIT. See [LICENSE](LICENSE).
