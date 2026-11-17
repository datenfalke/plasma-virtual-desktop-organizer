#!/bin/sh
# reorder.sh — Reihenfolge der virtuellen Desktops LIVE aendern (ohne Logout),
# via KWin-Scripting (workspace.moveDesktop, KWin 6.7+). Wayland & X11.
#
#   reorder.sh --swap A B          Positionen A und B tauschen (1-basiert)
#   reorder.sh --move FROM TO       Desktop von Position FROM nach TO schieben
#   reorder.sh --order P1 P2 ... PN  vollstaendige neue Reihenfolge (Positionen)
#
# Aktuelle Reihenfolge ansehen:
#   qdbus --literal org.kde.KWin /VirtualDesktopManager \
#         org.kde.KWin.VirtualDesktopManager.desktops
set -eu

QDBUS=qdbus
command -v qdbus >/dev/null 2>&1 || QDBUS=qdbus6

usage() {
  sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-2}"
}

[ "$#" -ge 1 ] || usage
num() { case "$1" in ''|*[!0-9]*) echo "Keine Zahl: $1" >&2; exit 2;; esac; }

case "$1" in
  --swap) [ "$#" -eq 3 ] || usage; num "$2"; num "$3"; INJECT="var OP='swap', A=$2, B=$3, ORDER=[];";;
  --move) [ "$#" -eq 3 ] || usage; num "$2"; num "$3"; INJECT="var OP='move', A=$2, B=$3, ORDER=[];";;
  --order)
    shift; [ "$#" -ge 2 ] || usage
    LST=""; for p in "$@"; do num "$p"; LST="$LST$p,"; done
    INJECT="var OP='order', A=0, B=0, ORDER=[$LST];";;
  -h|--help) usage 0;;
  *) usage;;
esac

JS="$(mktemp /tmp/vdr-reorder.XXXXXX.js)"
trap 'rm -f "$JS"' EXIT

{
  printf '%s\n' "$INJECT"
  cat <<'JSEOF'
print("VDRREORDER: start OP=" + OP);
try {
  var ds = workspace.desktops, n = ds.length, i, p;
  // Ziel-Reihenfolge ORDER2 (1-basierte Positionen) bestimmen
  var ORDER2 = [];
  if (OP === "order") { ORDER2 = ORDER; }
  else if (OP === "swap") {
    for (i = 1; i <= n; i++) ORDER2.push(i);
    if (A >= 1 && A <= n && B >= 1 && B <= n) { var t = ORDER2[A-1]; ORDER2[A-1] = ORDER2[B-1]; ORDER2[B-1] = t; }
  } else if (OP === "move") {
    for (i = 1; i <= n; i++) ORDER2.push(i);
    if (A >= 1 && A <= n && B >= 1 && B <= n) { var it = ORDER2.splice(A-1, 1)[0]; ORDER2.splice(B-1, 0, it); }
  }
  if (ORDER2.length !== n) { print("VDRREORDER: ABORT order length " + ORDER2.length + " != " + n); }
  else {
    var seen = {}, okp = true;
    for (i = 0; i < n; i++) { var v = ORDER2[i]; if (v < 1 || v > n || seen[v]) { okp = false; break; } seen[v] = 1; }
    if (!okp) { print("VDRREORDER: ABORT keine gueltige Permutation"); }
    else {
      // workspace.moveDesktop (KWin 6.7+) verschiebt Desktops samt UUID und Fenstern
      var TARGET = [];
      for (i = 0; i < n; i++) TARGET.push(ds[ORDER2[i]-1]);
      for (p = 0; p < n; p++) workspace.moveDesktop(TARGET[p], p);
      print("VDRREORDER: done");
    }
  }
} catch (e) { print("VDRREORDER: ERROR " + e); }
print("VDRREORDER: end");
JSEOF
} > "$JS"

PN="vdrreorder"
$QDBUS org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript "$PN" >/dev/null 2>&1 || true
$QDBUS org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$JS" "$PN" >/dev/null 2>&1
$QDBUS org.kde.KWin /Scripting org.kde.kwin.Scripting.start >/dev/null 2>&1

# Ergebnis aus dem journal melden (best effort)
RES="$(journalctl --user --since '6 seconds ago' --no-pager 2>/dev/null | grep -oE 'VDRREORDER: (done|ABORT.*|ERROR.*)' | tail -1 || true)"
[ -n "$RES" ] && echo "$RES" || echo "Reorder angewendet (Status nicht aus journal lesbar)."
