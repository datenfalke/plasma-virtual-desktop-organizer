# <img src="icon.svg" width="40" align="top" alt=""> Virtual Desktop Reorder

A KDE Plasma 6 widget (plasmoid) that lets you **reorder your virtual desktops by
drag & drop — live, without logging out** — while keeping every window on its
desktop. Double-click a desktop to switch to it, and pin the popup to keep it open.

![Virtual Desktop Reorder popup](screenshots/widget.png)

The panel button shows the name of the current desktop:

![Panel button](screenshots/panel.png)

## Features

- **Reorder by drag & drop** — grab a desktop by its handle, drop it where you want,
  hit *Apply*. The new order is applied **live**, no logout or KWin restart.
- **Windows follow** — every window stays on its desktop after reordering.
- **Double-click to switch** — double-click a desktop to jump to it (replaces the
  pager for switching).
- **Add & rename** — create a new desktop (＋ button, Ctrl+N) and rename desktops
  inline (rename button, F2) right in the popup.
- **Keyboard control** — open the popup via its global shortcut and navigate, reorder,
  switch and apply without touching the mouse.
- **Current desktop in the panel** — the panel button shows the name of the current
  desktop next to the icon.
- **Pin the popup** — keep the popup open while you rearrange.
- **Fixed window tiles (optional)** — two fixed tiles per monitor, the same on every
  virtual desktop; every window sits in exactly one tile. Switch it on in the popup,
  set it up in the widget's settings. Runs as a KWin script installed by `install.sh`.
- **Reactive** — the list updates automatically when desktops are added, removed or
  renamed elsewhere (e.g. in System Settings).
- **Localized** — English and German UI (`ki18n`); more translations welcome.

## Why this exists

KWin's DBus interface offers **no way to reorder existing virtual desktops**, and the
usual `kwriteconfig6` + `qdbus … reconfigure` trick does **not** apply a reorder at
runtime (verified on Plasma 6.7). The only
"supported" path used to be editing `kwinrc` and logging out.

This widget instead drives **KWin's scripting engine** (`org.kde.KWin /Scripting`,
via `qdbus`), whose `workspace.moveDesktop(desktop, position)` moves a desktop —
UUID, name, windows and all per-desktop settings such as tile layouts — to a new
position. KWin persists the new order to `kwinrc` itself (so it survives the next
logout too).

Desktop names (when adding or renaming) are passed to KWin's DBus API POSIX-quoted,
so names with spaces, quotes, `$` or `;` arrive verbatim.

## Requirements

- KDE Plasma 6 with `workspace.moveDesktop` in KWin scripting (verified on Plasma 6.7)
- KWin (Wayland or X11)
- `qdbus` (or `qdbus6`) and `kpackagetool6` — part of a standard Plasma install

## Installation

From source:

```sh
git clone https://github.com/datenfalke/plasma-virtual-desktop-organizer.git
cd plasma-virtual-desktop-organizer
./install.sh
```

Then add the widget to a panel or the desktop via **Add Widgets…** → *Virtual
Desktop Reorder* (German UI: *Arbeitsflächen umsortieren*).

`install.sh` installs/updates the package with `kpackagetool6` and restarts
`plasmashell`. To install manually:

```sh
kpackagetool6 --type Plasma/Applet --install package    # first time
kpackagetool6 --type Plasma/Applet --upgrade package    # update
```

## Usage

Click the panel icon to open the list of desktops.

- **Reorder:** drag an entry by its handle (↕), then click **Apply**. **Reset**
  discards unsaved changes.
- **Switch:** **double-click** an entry to switch to that desktop.
- **Add:** the **＋** button appends a new desktop and opens its name for editing.
- **Rename:** the rename button on a row (or F2) edits the name inline; Enter saves,
  Esc cancels, clicking elsewhere saves.
- **Pin:** the pin button (top-right) keeps the popup open when it loses focus.
- **Fixed window tiles:** the switch at the bottom turns them on or off; the gear button
  next to it opens the settings (split per monitor, start tile per program, windows
  that stay floating). Drag a window into a tile to move it there. Meta+←/→ moves the
  active window to the previous/next tile, Meta+↑/↓ cycles through the windows in a
  tile, Meta+F floats a window or snaps it back (*System Settings → Shortcuts → KWin*).
  The settings live in `kwinrc` under `[Script-de.datenfalke.fixedtiles]`.

### Keyboard

Assign a global shortcut in the widget's settings (*Configure… → Keyboard Shortcuts*).
When the popup opens, the list has focus and the current desktop is selected.

| Key | Action |
|---|---|
| ↑ / ↓, Home / End | select a desktop |
| Ctrl+↑ / Ctrl+↓ (or Alt) | move the selected desktop up / down |
| Enter | switch to the selected desktop (closes the popup unless pinned) |
| Ctrl+Enter / Ctrl+S | apply the new order |
| Ctrl+Z | reset unsaved changes |
| F2 | rename the selected desktop |
| Ctrl+N | add a new desktop |
| Esc | close the popup |
| Tab | move focus to the buttons |

## CLI helper

The same live-reorder logic is available as a standalone script, handy for scripting
or shortcuts:

```sh
./reorder.sh --swap 1 2          # swap positions 1 and 2
./reorder.sh --move 3 1          # move the desktop at position 3 to position 1
./reorder.sh --order 3 1 2 …     # full new order, given as positions
```

Inspect the current live order:

```sh
qdbus --literal org.kde.KWin /VirtualDesktopManager \
      org.kde.KWin.VirtualDesktopManager.desktops
```

## How it works (short)

1. The widget reads names and the current desktop reactively via
   `TaskManager.VirtualDesktopInfo`, and the **order** from KWin's DBus `desktops`
   property (see notes).
2. On *Apply* it generates a small KWin script embedding the target UUID order and
   loads it with `qdbus … /Scripting loadScript|start`.
3. The script calls `workspace.moveDesktop(TARGET[p], p)` for each position in turn;
   windows and the current desktop simply stay with their desktop.

## Limitations / notes

- `VirtualDesktopInfo` doesn't signal reorders, and clients that connect after a
  `moveDesktop` (e.g. after a `plasmashell` restart) see the *creation* order until the
  next login — the stock pager too. The widget therefore takes the order from KWin's
  DBus `desktops` property and re-reads it after *Apply* and when the popup opens.
- The pin state is transient (resets on `plasmashell` restart / logout).
- Out of scope: removing desktops (System Settings does that), multi-monitor logic,
  Activities.

## Development

```
package/                      the plasmoid
├── metadata.json             plugin metadata (Plasma/Applet)
└── contents/
    ├── ui/
    │   ├── main.qml          PlasmoidItem: compact + full representation
    │   ├── KWinDesktops.qml  read (VDI + KWin order) + apply/switch/add/rename
    │   ├── ReorderView.qml   drag-&-drop list, buttons, pin, double-click, tiles switch
    │   └── ConfigTiles.qml   settings page for the fixed window tiles
    ├── config/               settings dialog pages (config.qml) + widget config (main.xml)
    └── locale/…/LC_MESSAGES/ compiled translations (.mo)
po/                           translation sources (.pot template + per-language .po)
kwin-fixedtiles/              KWin script: fixed window tiles (switch + settings in the widget)
install.sh                    install/update + restart plasmashell
reorder.sh                    CLI for live reorder (same core as the widget)
screenshots/                  README images
icon.svg                      project icon
```

Test the full representation in isolation without touching your panel:

```sh
plasmawindowed de.datenfalke.desktopreorder
```

Watch for QML/runtime errors:

```sh
journalctl --user -f | grep -iE 'desktopreorder|ReorderView|KWinDesktops'
```

### Translations

UI strings use `ki18n` (`i18n()` / `i18nc()` / `i18np()`); the source language is
English. The translation domain is `plasma_applet_de.datenfalke.desktopreorder`.
Translations are bundled in the package under
`package/contents/locale/<lang>/LC_MESSAGES/<domain>.mo`.

```sh
DOMAIN=plasma_applet_de.datenfalke.desktopreorder

# 1. Update the template from the sources
xgettext --from-code=UTF-8 --language=C \
  --keyword=i18n:1 --keyword=i18nc:1c,2 --keyword=i18np:1,2 --keyword=i18ncp:1c,2,3 \
  -o po/$DOMAIN.pot package/contents/ui/*.qml

# 2. Start a new language (e.g. French) or merge into an existing one
msginit --locale=fr --input=po/$DOMAIN.pot --output=po/fr.po
# msgmerge --update po/de.po po/$DOMAIN.pot     # for an existing translation

# 3. Translate po/<lang>.po, then compile into the package
msgfmt po/fr.po -o package/contents/locale/fr/LC_MESSAGES/$DOMAIN.mo
```

Contributions welcome — see [`CLAUDE.md`](CLAUDE.md) for an architecture overview and
the non-obvious gotchas (QML drag handle setup, string quoting in the generated
script, plasmashell reload).

## License

[GPL-3.0-or-later](LICENSE) © Falco Kleinschmidt
