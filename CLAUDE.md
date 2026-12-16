# CLAUDE.md

Guidance for Claude Code (and humans) working in this repository.

## What this is

A KDE Plasma 6 plasmoid that reorders virtual desktops by drag & drop **live, without
logging out**, keeping windows on their desktops. Also: double-click a desktop to
switch to it, add and rename desktops, a pin button to keep the popup open, and the
name of the current desktop next to the icon in the panel, and an optional fixed window
grid (KWin script `kwin-fixedtiles/`, switched and set up from the widget).

Target environment: Plasma 6 (developed on 6.7), Qt6/QML, KF6, Wayland (X11 works
too). Single-user widget; no build system — it's QML loaded by plasmashell.

## The one idea that makes this work

KWin's **DBus** API can't reorder desktops, and
`qdbus org.kde.KWin /KWin reconfigure` does **not** apply a reorder at runtime
(empirically confirmed on Plasma 6.7). `org.kde.KWin.VirtualDesktopManager`
only exposes `createDesktop` / `removeDesktop` / `setDesktopName` and a read-only
`desktops` list.

Solution: drive **KWin's scripting engine**, which has
`workspace.moveDesktop(desktop, position)` (0-based; verified on KWin 6.7.5, not on
DBus). It moves the desktop object itself — UUID, name, windows, per-desktop tile
layouts — and KWin writes the new `Id_N=` order to `kwinrc`. Calling it for
`TARGET[0..n-1]` in turn yields the target order. (Until v0.3 the widget kept UUIDs at
their positions and moved name + windows instead; that left UUID-keyed settings such
as `[Tiling][<desktop>]` behind. Don't go back to it.)

Apply flow (in `KWinDesktops.qml`):
1. Build a JS string `var TARGET=[<uuids in target order>]; <scriptCore>`.
2. Write it to a temp file and run
   `qdbus org.kde.KWin /Scripting … loadScript <file>; … start` (fallback `qdbus6`).
3. The script calls `moveDesktop` per position; the same shell command then reads
   KWin's `desktops` property, and `applyFinished(ok)` compares that to the target.

Switching, adding and renaming go through `vdmCall` → `qdbus … VirtualDesktopManager`:
`current` (writable property, UUID), `createDesktop(position, name)`,
`setDesktopName(id, name)`. Names are user data → always `shellQuote()`d.

## Files

- `package/contents/ui/main.qml` — `PlasmoidItem`; compact (icon + name of the current
  desktop; icon only on vertical panels) + full representation;
  owns the `KWinDesktops` logic object; passes `root` to `ReorderView` as `plasmoidItem`
  (for the pin button).
- `package/contents/ui/KWinDesktops.qml` — reads desktops via
  `TaskManager.VirtualDesktopInfo` (names) + KWin DBus (order); `applyOrder(targetIds)`,
  `switchTo(id)`, `createDesktop(pos, name)`, `renameDesktop(id, name)`, `currentName`,
  fixed tiles `tilesInstalled`/`tilesEnabled`/`setTilesEnabled`/`writeTilesConfig`; holds the
  KWin `scriptCore` and `buildApplyCommand`. Uses `Plasma5Support.DataSource`
  (engine `executable`) to run shell commands.
- `package/contents/ui/ReorderView.qml` — the UI: drag-&-drop `ListView`, Apply/Reset,
  pin button, double-click-to-switch, add (+ / Ctrl+N), inline rename (F2),
  current-desktop highlight, reactive rebuild, fixed-tiles switch + settings button.
- `package/contents/ui/ConfigTiles.qml` — settings page for the fixed tiles (`config/config.qml`
  lists it). Reads `kwinrc [Script-de.datenfalke.fixedtiles] Config` (JSON) itself, but saves
  only via `cfg_tilesConfig` (widget config, `config/main.xml`); `main.qml` passes changes to
  `KWinDesktops.writeTilesConfig` (kwinrc + reload). Never run the write from the page: on OK the
  dialog destroys the page at once, and the running command with it.
- `kwin-fixedtiles/` — KWin script `de.datenfalke.fixedtiles`: two fixed tiles per monitor, the
  same on every desktop; every window sits in one tile. Off by default; switched in the popup
  (`[Plugins] de.datenfalke.fixedtilesEnabled` + `Scripting.start` / `unloadScript`). Reads its
  config with `readConfig("Config")` on (re)load. Shortcut action names `FixedTiles*` are kept
  from its predecessor `fixed-tiles` (which `install.sh` migrates and removes).
- (Removed in 0.7.0: `kwin-script/`, KWin script `de.datenfalke.sharedgeometry`, which kept
  windows on several desktops at one geometry because KWin 6.4+ keeps tile layouts per desktop.
  The fixed tiles cover that; it's in the git history if KWin's own tiling needs it again.)
- `reorder.sh` — standalone CLI with the same core (`--swap` / `--move` / `--order`).
- `install.sh` — install/upgrade via `kpackagetool6` + restart plasmashell.
- `po/` — translation sources; `icon.svg` — project icon; `screenshots/` — README images.

## Build / install / test

```sh
./install.sh                                   # install/upgrade + restart plasmashell
kpackagetool6 -t Plasma/Applet -u package      # just upgrade the package files

# Isolated UI test (no panel needed). Shows the *compact* rep by default; to see the
# full list, temporarily set `preferredRepresentation: fullRepresentation` in main.qml.
plasmawindowed de.datenfalke.desktopreorder

# Lint (treat only "<file>:<line> :" lines as real parser errors):
qmllint package/contents/ui/*.qml

# Runtime errors:
journalctl --user -f | grep -iE 'desktopreorder|ReorderView|KWinDesktops'

# Current live order (ground truth for verifying a reorder):
qdbus --literal org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager.desktops
```

## Gotchas learned the hard way (don't re-discover these)

- **Reloading an installed widget:** upgrading the package does **not** reload an
  instance already on a panel. You must restart plasmashell. `kquitapp6 plasmashell`
  sometimes doesn't actually quit it — verify the PID changed and `kill` it as a
  fallback. On systemd sessions restart it with
  `kquitapp6 plasmashell; systemctl --user start plasma-plasmashell.service` (wait for
  the old process to exit first) rather than launching `plasmashell` from your shell:
  a plasmashell started from a terminal or agent session passes that session's
  environment on to every app launched from the panel. Clearing `~/.cache/plasmashell/qmlcache` avoids stale compiled QML. Bumping
  `Version` in `metadata.json` also helps force a fresh load.
- **`Kirigami.ListItemDragHandle`:** the dragged `listItem` must be a **child** of the
  ListView delegate, *not* the delegate itself (the handle reparents it during the
  drag). Here the delegate is an `Item` wrapper containing the row `Item` (= `listItem`).
- **Binding loop trap:** do **not** give the `ListView` an `id` of `listView` — the drag
  handle has its own `listView` property, so `listView: listView` self-references and
  loops (drag silently breaks). The ListView is named `deskList`.
- **`Loader` as delegate loses model context:** an external `Component` loaded via
  `Loader.sourceComponent` doesn't get `model`/`index` → empty labels. Use an inline
  `Item` delegate with `required property` (model roles), as done here.
- **QML string quoting:** a straight ASCII `"` inside a double-quoted QML string ends
  the string early ("Expected token identifier"). Avoid literal quotes in UI strings.
- **Generated KWin script:** `scriptCore` must contain **no single quotes** — it's wrapped
  in `'…'` to pass through the shell. Use only double quotes / no apostrophes (even in
  comments). UUIDs are hex+dash, so they're shell-safe. Desktop names never go into the KWin
  script; for DBus calls they go through `shellQuote()` (no `/'/` regex in QML —
  xgettext parses QML as C and chokes on it).
- **KWin script output:** `print(...)` goes to the journal under `kwin_wayland`, not to
  qdbus. Don't rely on it for status; verify by re-reading the `desktops` property.
- **Never take the desktop order from `VirtualDesktopInfo`.** After `moveDesktop` it
  emits no `…Changed`, and clients connecting later (plasmashell restart, a fresh
  `qml6`) get the *creation* order until next login (KWin's Wayland protocol side
  isn't updated; DBus is). `KWinDesktops.order` comes from
  `qdbus --literal … VirtualDesktopManager.desktops` (UUIDs regex-parsed);
  `readDesktops()` sorts VDI's ids/names by it. Refreshed on start, on VDI id changes,
  after Apply and on popup open.
- **Debounce rebuilds.** VDI emits `desktopIdsChanged`/`desktopNamesChanged` once per
  desktop on load (~70 signals for 24 desktops); an undebounced `rebuild()` per signal
  blocked the GUI ~12 s (blank list, timers starved). Use `rebuildDebounce`, which
  also skips while a name is being edited. In `plasmawindowed` the window often isn't
  active, so the inline rename field loses focus and commits at once — test-only.
- **KWin scripts and config:** `readConfig()` sees new kwinrc values after `unloadScript` +
  `start` (no `reconfigure` needed); `start()` re-reads `[Plugins]` and loads enabled scripts that
  aren't running, and never loads disabled ones. There is no `writeConfig` and no `i18n` in KWin
  JS scripts (shortcut descriptions are English).
- **`reconfigure` is useless for reordering** — it won't re-apply desktop order live and
  won't rewrite the `[Desktops]` block. Don't go down the kwinrc-rewrite path.

## Verified API facts (Plasma 6.7)

- `TaskManager.VirtualDesktopInfo`: `desktopIds` (QVariantList of UUID strings),
  `desktopNames` (QStringList), `numberOfDesktops` (int), `currentDesktop` (QVariant
  UUID), all read-only with `…Changed` signals.
- `org.kde.KWin /Scripting`: `loadScript(path[, pluginName])`, `start()`,
  `unloadScript(pluginName)`.
- `PlasmoidItem.hideOnWindowDeactivate` (writable) controls the pin behaviour.

## Localization (i18n)

- **All user-facing strings must use `ki18n`:** `i18n("…")`, `i18nc("context", "…")`,
  `i18np("singular %1", "plural %1", n)`. The source language is **English** (the
  `msgid`). Never hardcode a display string. `%1` placeholders, not string concat.
- Translation domain: `plasma_applet_de.datenfalke.desktopreorder` (Plasma derives
  `plasma_applet_<pluginId>` automatically — no manual `i18nd` needed).
- Translations live **inside the package**:
  `package/contents/locale/<lang>/LC_MESSAGES/plasma_applet_de.datenfalke.desktopreorder.mo`.
  KPackage loads them.
- Sources for translators are in `po/` (`…​.pot` template + `de.po`).
- Workflow when you add/change a string:
  ```sh
  DOMAIN=plasma_applet_de.datenfalke.desktopreorder
  xgettext --from-code=UTF-8 --language=C \
    --keyword=i18n:1 --keyword=i18nc:1c,2 --keyword=i18np:1,2 --keyword=i18ncp:1c,2,3 \
    -o po/$DOMAIN.pot package/contents/ui/*.qml
  msgmerge --update po/de.po po/$DOMAIN.pot          # refresh existing translations
  # …translate the new msgstr in po/de.po…
  msgcmp po/de.po po/$DOMAIN.pot                     # verify msgids match exactly
  msgfmt po/de.po -o package/contents/locale/de/LC_MESSAGES/$DOMAIN.mo
  ```
- Verify a language without changing your session: `LANGUAGE=en_US plasmawindowed …`.
- Desktop **names** are user data and are never translated.

## Conventions

- Indentation: 4 spaces in QML, matching surrounding code.
- License: GPL-3.0-or-later.
- Plugin id: `de.datenfalke.desktopreorder`.
- `metadata.json`: default `Name`/`Description` are English; German via the `[de]`
  suffix keys.

## Safety

If you experiment with `kwinrc` directly, back it up first. Prefer the scripting approach;
it never edits `kwinrc` directly and is fully reversible by re-applying an order.
