# Hangar — design

Status: design notes, written before the first build · 2026-12-18

## Why

AeroSpace (nikitabobko/AeroSpace, MIT, v0.21.3) tiles windows well but is built for
"advanced users and developers": config only by hand-edited TOML, no GUI ("AeroSpace will never
provide a GUI for configuration", README), no way to see your shortcuts. Newcomers
typically struggle with three things:

1. moving a window to another desktop or screen;
2. splitting a screen the way you want;
3. going from three screens to one when unplugging the laptop, and back.

The goal is the best UI/UX feeling. The app makes AeroSpace visible, clickable and safe to
configure, without replacing it.

Audience: anyone running AeroSpace who wants a visual layer on top.

## Goals

- See at a glance which screens, desktops and windows exist, and where.
- Move windows between desktops/screens and change layouts with the mouse or plain words, never
  needing to remember a shortcut; and learn the shortcuts along the way.
- Change AeroSpace settings from the app, saved only after they are proven valid.
- Several **setups**, each tied to a set of connected screens, switched automatically.
- Feels like a first-class Mac app: fast, animated, native materials, keyboard and mouse both work.

## Non-goals (for now)

- Replacing AeroSpace, forking it, or patching it.
- First-run onboarding for people who have never used AeroSpace (initial scope only; later added).
- Live window thumbnails (need Screen Recording permission). Optional later in C.
- Other OSes.

## Anti-goals (would be a failure even if it works)

- Ever leaving AeroSpace with a broken or half-written config.
- Losing settings the user wrote by hand that the app doesn't understand.
- Interrupting: no modal dialogs for routine events; a screen change is a quiet toast.
- Anything personal hard-coded (screen names, app list, a particular person's shortcuts). All of it is data.
- Becoming another thing to maintain that the user must think about: it should just run.

## Constraints

- Talks to AeroSpace only through its public CLI (`/opt/homebrew/bin/aerospace` or `which aerospace`):
  - state: `list-monitors`, `list-workspaces`, `list-windows --all`, `list-apps`, all with `--json`
  - live events: `subscribe --all` (JSON lines: focus-changed, focused-monitor-changed,
    focused-workspace-changed, mode-changed, window-detected, binding-triggered)
  - shortcuts: `config --get mode --keys`, `config --get mode.<m>.binding --json` (only `mode.*`
    is readable this way; everything else the app reads from the TOML file itself)
  - actions: `move-node-to-workspace`, `move-node-to-monitor`, `join-with`, `layout`, `focus`,
    `workspace`, `balance-sizes`, `flatten-workspace-tree`, `trigger-binding`, etc.
  - validation: `reload-config --dry-run --no-gui` (validates the config at the live path) and
    `reload-config --no-gui`.
- AeroSpace reads `~/.aerospace.toml` or `$XDG_CONFIG_HOME/aerospace/aerospace.toml`; the app uses
  `config --config-path` to find the live one.
- AeroSpace is pre-1.0; config format and CLI can change. The app checks `aerospace --version` and
  degrades (read-only map) on an unknown major change rather than writing.
- Known upstream bug in 0.22.1: hang after display disconnect + lid close (discussion #2460). The app
  must not trigger extra reloads during a disconnect storm (debounce, see Setups).
- Native Swift app; built and tested on a Mac.
- Developed on macOS 26. Minimum supported version is the builder's call, not below 14.

## Approaches considered

1. **Native Swift app (chosen).** One menu-bar app holding all three surfaces. Best Mac feel, light,
   normal for open-source Mac utilities. Costs more build effort; only buildable on a Mac.
2. Web UI (Tauri/Electron). Faster UI iteration, but not native-feeling, heavier, and the overlay
   across all screens plus global hotkeys get hacky; cross-platform is worthless (AeroSpace is
   Mac-only).
3. Existing pieces (Raycast extension + SketchyBar). Fastest, but three loose things instead of a
   product, no home for settings, excludes non-Raycast users.

Option 1 was picked.

## Decisions

- All three surfaces, built in order **A → B → C**.
- **A · Menu-bar map** (first): click the icon to see screens → desktops → windows; drag a window
  onto another desktop or screen; current setup name and layout controls one click away; "Undo last
  change".
- **B · Command palette** (second): one key opens a search box; type plain words ("send obsidian
  to…"), pick an action; each result shows its shortcut so the user learns it.
- **C · Overview** (third): hold a key, screens dim, all screens and desktops shown, drag windows
  between them, release. **Starts without live thumbnails** (app icon + name boxes); thumbnails an
  opt-in later.
- **The app writes settings**, but only "after it is sure it is correct".
- **Multiple configs ("setups"), switched automatically by which screens are connected** — not just
  "one screen vs many", any combination.
- Plus quality-of-life features.

## Proposals

**Setups**
- A setup = a name + a *screen fingerprint* (the set of connected displays, identified by vendor,
  model and serial from CoreGraphics, falling back to name) + the screen-dependent part of the
  config: which desktop goes on which screen (`workspace-to-monitor-force-assignment`) and gaps.
- Everything else (shortcuts, app → desktop rules, modes, callbacks) is a **shared base**, so a
  shortcut changed once applies in every setup.
- The live `~/.aerospace.toml` is generated = base + active setup. Sections the app does not
  understand are carried over verbatim (TOML parse that preserves unknown keys and, ideally,
  comments).
- On screen change: debounce (~2 s, until the display set is stable), match fingerprint, write,
  validate, reload. A quiet toast says "Switched to Desk". No reload if the setup didn't change.
- Unknown combination: use the closest setup (most screens in common), toast "New setup: LG 27" +
  laptop · using Desk", one-click "Save as new setup".
- Manual pick from the menu bar stays until the screens change again.
- First run: import the existing config as the base and create one setup for the current screens.
  Nothing is written until the first change.

**Safe saving**
- Every write: back up current live file (timestamped, keep last 20 in Application Support), write
  candidate to the live path, `reload-config --dry-run --no-gui`; on failure restore the backup
  immediately, show the error in plain words, nothing applied. On success, `reload-config --no-gui`.
- Before saving a settings change, a plain-language preview ("Slack will open on desktop 2, on the
  Samsung"), not a file diff (diff available behind a disclosure).
- "Undo last change" = restore previous backup + reload. History list in settings.
- If AeroSpace isn't running, the app shows that and offers to start it; it never edits blind.

**Quality of life**
- Key guide: on `mode-changed` to any non-main mode, a small floating panel lists that mode's keys
  (read from `config --get mode.<m>.binding`), with human labels; disappears on return to main.
  Also on demand from the menu.
- Plain words everywhere: an action-label table maps commands to English ("join-with left" →
  "Put next to the window on the left"). Unknown commands show raw.
- Shortcut editor in settings: record a key combo, warn on clashes inside the config.
- App rules editor: pick a running app, pick a desktop (or "always floating"); writes
  `on-window-detected` entries.
- Stray desktops (auto-created ones like 7/8/9 that have no shortcut) are shown greyed with a
  "Tidy up" that moves their windows to a real desktop.
- Launch at login; respects Reduce Motion and Dark Mode.

**Look and feel**
- SwiftUI with AppKit where needed (NSPanel for floating key guide, palette and overlay; global
  hotkeys). System materials (vibrancy), SF Symbols, spring animations, drag with a lifted shadow.
- The map draws screens to scale and in their real arrangement (from NSScreen frames); a portrait
  screen looks portrait.

## Decisions after the builder check

1. **File model: verbatim base + managed block.** The live file is the base *as text*, comments and
   unknown keys untouched, plus one block at the end between markers
   (`# >>> aerospace-companion: managed, do not edit` … `# <<<`) holding the active setup's
   `[workspace-to-monitor-force-assignment]` and `[gaps]`. On first run those two tables are cut
   out of the base text into the first setup (verbatim). No general TOML re-serialiser: comments
   survive by construction. Edits the app makes to the base (a shortcut, an app rule) are targeted
   text edits of the specific line/block, validated by dry-run like everything else.
2. **Hand edits stay allowed.** The app keeps a hash of what it last wrote. If the live file changed
   outside the app (another tool, a text editor), the base part is re-imported as the new base and a
   quiet toast says so; nothing is overwritten. An edit inside the managed block is copied into the
   active setup.
3. **Setups store AeroSpace's own monitor patterns** (`'main'`, `'built-in'`, names, regex, numbers)
   verbatim. The screen fingerprint is only for *choosing* the setup, never written into the TOML.
   Every assignment the app writes ends with a fallback to `'main'`, so a desktop whose screen is
   missing lands on the main screen (AeroSpace's own behaviour with lists).
4. **Identical monitors**: fingerprint = multiset of (vendor, model, serial-if-any). Two identical
   monitors without serials match as "two of that model"; telling them apart is out of scope for v1.
5. **Closest setup** for an unknown combination: most fingerprint entries in common, tie → most
   recently used. Desktops for absent screens fall back via point 3.
6. **Tidy up** moves a stray desktop's windows to the visible desktop on the same screen.
7. **Drag semantics**: in A, drag moves a window between desktops and screens only; layout changes
   are buttons (split left/right/up/down, side by side ↔ stacked, equal sizes, reset). In C, the same,
   plus dropping onto a window's edge joins with it (`join-with`) — C only.
8. **Palette (B)** is offline fuzzy search over a generated action list (actions × running apps ×
   desktops × screens × setups), not language parsing.
9. **Unknown AeroSpace major version**: the app becomes read-only *and* stops auto-switching setups,
   with a persistent note in the menu explaining why.

## Left to the builder

- Project structure, module boundaries, TOML library, how to wrap the CLI (a `Process`-based client
  with a long-lived `subscribe` reader is the obvious one), testing approach (the CLI client and the
  config generator must be testable without AeroSpace running: fixture JSON and TOML).
- Hotkeys for B and C (must not clash with the user's own bindings: read them from the config).
- App name and icon.
- Exact debounce, backup count, toast design.
- Distribution: a local build installed in /Applications was enough at first.
