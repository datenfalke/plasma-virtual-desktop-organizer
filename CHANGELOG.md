# Changelog

All notable changes to this project are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/).

## [0.7.0] – 2026-12-16

### Added
- **Fixed window tiles** (KWin script `de.datenfalke.fixedtiles`, `kwin-fixedtiles/`,
  installed by `install.sh`, off by default): two fixed tiles per monitor, the same on
  every virtual desktop; every window sits in exactly one tile. Switch in the popup,
  settings page in the widget (split per monitor, start tile per program, floating
  windows), stored in `kwinrc [Script-de.datenfalke.fixedtiles]`. Replaces the standalone
  script `fixed-tiles`, which `install.sh` disables and removes (its on/off state and
  shortcuts carry over).

### Removed
- **KWin script `de.datenfalke.sharedgeometry`** — the fixed tiles cover its job.
  Already installed copies are left alone; remove with
  `kpackagetool6 -t KWin/Script -r de.datenfalke.sharedgeometry`.

### Fixed
- **＋ did nothing at 25 desktops.** KWin's hard limit is 25 and it silently ignores
  more; the button and Ctrl+N are now disabled at the limit.
- `install.sh` restarts plasmashell through `plasma-plasmashell.service` when it runs,
  so apps launched from the panel don't inherit the installer's environment.

## [0.6.0] – 2026-11-17

### Added
- **Current desktop name in the panel**: the panel button shows the name of the
  current virtual desktop next to the icon (horizontal panels only).

## [0.5.0] – 2026-10-16

### Added
- **Add desktops** from the popup: ＋ button / Ctrl+N appends a new desktop and opens
  its name for editing.
- **Rename desktops inline**: rename button on each row / F2; Enter saves, Esc cancels.

### Fixed
- **Wrong order after a plasmashell restart.** After `moveDesktop`, clients that
  connect later get the creation order from `VirtualDesktopInfo` until next login.
  The widget now reads the order from KWin's DBus `desktops` property (also used to
  confirm *Apply*, replacing the polling loop).
- **Popup could stay blank for seconds.** `VirtualDesktopInfo` reports every desktop
  separately (ids + names), and each signal rebuilt the whole list; with 24 desktops
  that blocked the UI for ~12 s on load. Rebuilds are now debounced.

## [0.4.0] – 2026-10-08

### Changed
- **Real reorder via `workspace.moveDesktop`** (KWin scripting, verified on 6.7.5).
  Desktops now move with their UUID, so per-desktop settings (tile layouts, window
  rules) travel along. Previously UUIDs stayed in place and only name + windows moved.
- `reorder.sh` uses the same approach.
- After *Apply* the widget waits until `VirtualDesktopInfo` shows the new order (it
  emits no change signal for reorders); the list is also re-read when the popup opens.

### Added
- **KWin script `de.datenfalke.sharedgeometry`** (`kwin-script/`, installed by
  `install.sh`): windows on several/all desktops keep the same position and size on
  every desktop, despite KWin's per-desktop tile layouts.

## [0.3.0] – 2026-09-23

### Added
- **Keyboard navigation.** When the popup opens (e.g. via the widget's global
  shortcut) the list gets focus with the current desktop selected. ↑/↓/Home/End
  select, Ctrl(or Alt)+↑/↓ move the selected desktop, Enter switches to it,
  Ctrl+Enter / Ctrl+S apply, Ctrl+Z resets, Esc closes. Focus frame on the selection.

## [0.2.0] – 2026-06-19

### Changed
- **Internationalization (`ki18n`).** All UI strings now go through
  `i18n()` / `i18nc()` / `i18np()` with English as the source language.
- `metadata.json` `Description` is now English (German via `Description[de]`).

### Added
- **German translation** bundled in the package
  (`contents/locale/de/LC_MESSAGES/plasma_applet_de.datenfalke.desktopreorder.mo`).
- `po/` with the `.pot` template and `de.po` source for translators.

## [0.1.4] – 2026-06-19

### Added
- **Pin button** in the popup header: toggles `hideOnWindowDeactivate` so the popup
  stays open while you rearrange.

## [0.1.3] – 2026-06-19

### Added
- **Double-click a desktop to switch to it** (sets KWin's `current` virtual desktop).
  Makes the widget a replacement for a separate pager when switching.
- Hint line: "Ziehen zum Sortieren · Doppelklick wechselt zum Desktop".

## [0.1.2] – 2026-06-19

### Fixed
- **Drag & drop now works.** Two issues resolved:
  - Binding loop on the drag handle's `listView` (the `ListView` id was shadowed by
    the handle's own `listView` property) — renamed the `ListView` to break it.
  - The dragged item must be a *child* of the delegate, not the delegate itself
    (per `Kirigami.ListItemDragHandle`); restructured the delegate as an `Item`
    wrapper containing the row.
- Desktop names render again (model context now reaches the delegate row).

## [0.1.0] – 2026-06-19

### Added
- Initial release.
- Lists virtual desktops reactively via `TaskManager.VirtualDesktopInfo`.
- Drag-and-drop reordering with *Apply* / *Reset*.
- **Live reorder without logout** via KWin scripting: keeps each desktop UUID at its
  position and moves name + windows so the visible order matches the drop, windows
  following along. KWin persists the result to `kwinrc`.
- Current desktop highlighted; current desktop follows its content after a reorder.
- `reorder.sh` CLI helper (`--swap` / `--move` / `--order`).
- `install.sh` install/update + plasmashell restart.
