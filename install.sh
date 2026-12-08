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

# KWin-Skript: geteilte Fenster behalten auf allen Arbeitsflächen dieselbe Geometrie.
KS="de.datenfalke.sharedgeometry"
kpackagetool6 -t KWin/Script -u "$DIR/kwin-script" 2>/dev/null || kpackagetool6 -t KWin/Script -i "$DIR/kwin-script"
kwriteconfig6 --file kwinrc --group Plugins --key "${KS}Enabled" true
Q=qdbus; command -v qdbus >/dev/null 2>&1 || Q=qdbus6
$Q org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript "$KS" >/dev/null 2>&1 || true
$Q org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true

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
