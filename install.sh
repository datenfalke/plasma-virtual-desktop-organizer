#!/bin/sh
# Installiert/aktualisiert das Plasmoid und startet plasmashell neu.
set -e

DIR="$(cd "$(dirname "$0")" && pwd)"
PKG="$DIR/package"
ID="de.datenfalke.desktopreorder"

if kpackagetool6 -t Plasma/Applet -l 2>/dev/null | grep -q "$ID"; then
    echo "Aktualisiere $ID ..."
    kpackagetool6 -t Plasma/Applet -u "$PKG"
else
    echo "Installiere $ID ..."
    kpackagetool6 -t Plasma/Applet -i "$PKG"
fi

# KWin-Skript: festes Fensterraster (Schalter und Einstellungen im Widget, anfangs aus).
Q=qdbus; command -v qdbus >/dev/null 2>&1 || Q=qdbus6
KS="de.datenfalke.fixedtiles"
kpackagetool6 -t KWin/Script -u "$DIR/kwin-fixedtiles" >/dev/null 2>&1 || kpackagetool6 -t KWin/Script -i "$DIR/kwin-fixedtiles"
$Q org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript "$KS" >/dev/null 2>&1 || true

# Vorgänger: eigenständiges Script fixed-tiles ablösen. War es an, bleibt das Raster an.
if kpackagetool6 -t KWin/Script -s fixed-tiles >/dev/null 2>&1; then
    echo "Ersetze das KWin-Script fixed-tiles durch de.datenfalke.fixedtiles ..."
    if [ "$(kreadconfig6 --file kwinrc --group Plugins --key fixed-tilesEnabled --default true)" = true ]; then
        kwriteconfig6 --file kwinrc --group Plugins --key "${KS}Enabled" true
    fi
    kwriteconfig6 --file kwinrc --group Plugins --key fixed-tilesEnabled --delete
    $Q org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript fixed-tiles >/dev/null 2>&1 || true
    kpackagetool6 -t KWin/Script -r fixed-tiles >/dev/null
fi
$Q org.kde.KWin /Scripting org.kde.kwin.Scripting.start >/dev/null 2>&1 || true

echo "Starte plasmashell neu ..."
# Unter systemd über den Dienst neu starten: ein aus dieser Shell gestartetes plasmashell
# würde ihre Umgebung an alle aus dem Panel gestarteten Programme weitergeben.
if systemctl --user is-active --quiet plasma-plasmashell.service 2>/dev/null; then
    systemctl --user restart plasma-plasmashell.service
else
    kquitapp6 plasmashell >/dev/null 2>&1 || true
    if command -v kstart >/dev/null 2>&1; then
        kstart plasmashell >/dev/null 2>&1 &
    elif command -v kstart6 >/dev/null 2>&1; then
        kstart6 plasmashell >/dev/null 2>&1 &
    else
        setsid plasmashell >/dev/null 2>&1 &
    fi
fi

echo "Fertig. Beim ersten Mal: Widget über „Widgets hinzufügen“ ins Panel ziehen"
echo "(Name: „Virtual Desktop Reorder“ / „Arbeitsflächen umsortieren“)."
