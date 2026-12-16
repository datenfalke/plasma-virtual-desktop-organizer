import QtQuick
import org.kde.taskmanager as TaskManager
import org.kde.plasma.plasma5support as Plasma5Support

// Kern-Logik: liest die virtuellen Desktops reaktiv und wendet eine neue
// Reihenfolge LIVE an (ohne Logout) via KWin-Scripting.
Item {
    id: kd

    // ---------- Lesen (reaktiv) ----------
    TaskManager.VirtualDesktopInfo { id: vdi }

    readonly property var desktopIds: vdi.desktopIds
    readonly property var desktopNames: vdi.desktopNames
    readonly property int numberOfDesktops: vdi.numberOfDesktops
    readonly property var currentDesktop: vdi.currentDesktop
    // Name der aktuellen Arbeitsflaeche (fuer die Anzeige in der Leiste).
    readonly property string currentName: {
        const i = Array.prototype.indexOf.call(vdi.desktopIds, vdi.currentDesktop)
        return i >= 0 && vdi.desktopNames[i] !== undefined ? "" + vdi.desktopNames[i] : ""
    }

    // Reihenfolge kommt von KWin (DBus), nicht von VDI: VDI meldet moveDesktop nicht per
    // Signal, und Clients, die sich danach verbinden (z.B. nach plasmashell-Neustart),
    // sehen bis zum naechsten Login die Erstellungsreihenfolge. VDI liefert nur Namen.
    property var order: []    // UUIDs in KWin-Reihenfolge

    readonly property string qdbusPrefix: 'Q=qdbus; command -v qdbus >/dev/null 2>&1 || Q=qdbus6; '
    readonly property string readOrderCmd:
        '$Q --literal org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager.desktops'

    function parseOrder(stdout) {
        const ids = [], re = /\(uss\) \d+, "([0-9a-f-]{36})"/g
        let m
        while ((m = re.exec("" + stdout)) !== null) ids.push(m[1])
        return ids
    }

    Plasma5Support.DataSource {
        id: orderExec
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => {
            orderExec.disconnectSource(sourceName)
            kd.setOrder(kd.parseOrder(data["stdout"]))
        }
    }

    // Nur bei echter Aenderung zuweisen: jedes orderChanged baut die Liste neu auf.
    function setOrder(ids) {
        if (ids.length > 0 && ids.join() !== order.join()) order = ids
    }

    // Entprellt: VDI meldet beim Start jeden Desktop einzeln (n x desktopIdsChanged).
    Timer {
        id: orderDebounce
        interval: 100
        onTriggered: orderExec.connectSource(kd.qdbusPrefix + kd.readOrderCmd + ' # ' + Date.now())
    }
    function refreshOrder() { orderDebounce.restart() }

    Connections {
        target: vdi
        function onDesktopIdsChanged() { kd.refreshOrder() }
    }
    Component.onCompleted: { refreshOrder(); refreshTiles() }

    // [{id, name}] in KWin-Reihenfolge; von KWin noch nicht gemeldete Desktops ans Ende.
    function readDesktops() {
        const ids = vdi.desktopIds, names = vdi.desktopNames, pos = {}
        order.forEach((id, i) => pos[id] = i)
        const list = []
        for (let i = 0; i < ids.length; i++) {
            const id = "" + ids[i]
            list.push({ id: id, name: "" + (names[i] !== undefined ? names[i] : ""),
                        key: pos[id] !== undefined ? pos[id] : order.length + i })
        }
        return list.sort((a, b) => a.key - b.key)
    }

    // ---------- Anwenden (live via KWin-Scripting) ----------
    signal applyFinished(bool ok, string message)

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => {
            const code = data["exit code"]
            const stderr = ("" + (data["stderr"] || "")).trim()
            exec.disconnectSource(sourceName)
            if (code !== 0) {
                kd.applyFinished(false, stderr || ("Exit-Code " + code))
                return
            }
            // Das Kommando liest am Ende KWins Reihenfolge -> direkt pruefen
            const ids = kd.parseOrder(data["stdout"])
            kd.setOrder(ids)
            const ok = ids.join() === kd.pendingIds.join()
            kd.applyFinished(ok, ok ? "" : i18n("KWin did not apply the new order"))
        }
        function run(cmd) { connectSource(cmd) }
    }

    // Generischer Reorder-Kern als KWin-Script.
    // WICHTIG: nur doppelte Quotes, KEINE Apostrophe -> sicher in '...' fuer die Shell.
    // workspace.moveDesktop (KWin 6.7+) verschiebt Desktops samt UUID und Fenstern;
    // TARGET[p] der Reihe nach auf Position p schieben ergibt die Zielreihenfolge.
    readonly property string scriptCore: `(function(){
var ds=workspace.desktops,n=ds.length,byId={},p;
if(TARGET.length!==n){print("VDRAPPLY: ABORT length "+TARGET.length+" != "+n);return;}
for(p=0;p<n;p++)byId[ds[p].id]=ds[p];
for(p=0;p<n;p++)if(!byId[TARGET[p]]){print("VDRAPPLY: ABORT unknown id");return;}
for(p=0;p<n;p++)workspace.moveDesktop(byId[TARGET[p]],p);
print("VDRAPPLY: done");
})();`

    // Baut das Shell-Kommando: schreibt das KWin-Script (mit Ziel-UUIDs) in eine
    // Temp-Datei und laedt es via qdbus (Fallback qdbus6).
    function buildApplyCommand(targetIds) {
        const arr = targetIds.map(id => '"' + id + '"').join(",")
        const js = "var TARGET=[" + arr + "];" + scriptCore   // enthaelt KEINE Apostrophe
        const pn = "vdrapply"
        const nonce = Date.now()
        return qdbusPrefix
             + 'F="$(mktemp /tmp/vdr-apply.XXXXXX.js)"; '
             + "printf '%s' '" + js + "' > \"$F\"; "
             + '$Q org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript ' + pn + ' >/dev/null 2>&1; '
             + '$Q org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$F" ' + pn + ' >/dev/null 2>&1; '
             + '$Q org.kde.KWin /Scripting org.kde.kwin.Scripting.start >/dev/null 2>&1; RC=$?; '
             + 'rm -f "$F"; ' + readOrderCmd + '; exit $RC # ' + nonce
    }

    property var pendingIds: []

    function applyOrder(targetIds) {
        if (!targetIds || targetIds.length === 0) {
            kd.applyFinished(false, i18n("Empty order"))
            return
        }
        pendingIds = targetIds.map(x => "" + x)
        exec.run(buildApplyCommand(targetIds))
    }

    // ---------- Wechseln / Anlegen / Umbenennen (DBus) ----------
    Plasma5Support.DataSource {
        id: vdmExec
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => vdmExec.disconnectSource(sourceName)
        function run(cmd) { connectSource(cmd) }
    }

    // Desktop-Namen sind Nutzerdaten -> POSIX-sicher in '...' quoten.
    // (ohne /'/-Regex: xgettext liest das als C-Zeichenkonstante)
    function shellQuote(s) {
        const q = "'"
        return q + ("" + s).split(q).join(q + "\\" + q + q) + q
    }

    function vdmCall(args) {
        vdmExec.run(qdbusPrefix
            + '$Q org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager.'
            + args + ' >/dev/null 2>&1 # ' + Date.now())
    }

    // Setzt KWins aktuellen Desktop auf die gegebene UUID (read-write Property).
    function switchTo(desktopId) {
        if (desktopId) vdmCall("current " + shellQuote(desktopId))
    }

    function createDesktop(position, name) {
        vdmCall("createDesktop " + position + " " + shellQuote(name))
    }

    function renameDesktop(desktopId, name) {
        if (desktopId) vdmCall("setDesktopName " + shellQuote(desktopId) + " " + shellQuote(name))
    }

    // ---------- Festes Fensterraster (KWin-Script de.datenfalke.fixedtiles) ----------
    readonly property string tilesId: "de.datenfalke.fixedtiles"
    property bool tilesInstalled: false   // von install.sh installiert? sonst kein Schalter
    property bool tilesEnabled: false

    // Jeder Befehl endet mit dem Lesen des Zustands -> Schalter zeigt, was wirklich gilt.
    readonly property string tilesStateCmd:
        'kpackagetool6 -t KWin/Script -s ' + tilesId + ' >/dev/null 2>&1 && echo installed; '
        + 'kreadconfig6 --file kwinrc --group Plugins --key ' + tilesId + 'Enabled --default false'

    Plasma5Support.DataSource {
        id: tilesExec
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => {
            tilesExec.disconnectSource(sourceName)
            const out = ("" + data["stdout"]).split("\n")
            kd.tilesInstalled = out.indexOf("installed") >= 0
            kd.tilesEnabled = out.indexOf("true") >= 0
        }
        function run(cmd) { connectSource(cmd + '; ' + kd.tilesStateCmd + ' # ' + Date.now()) }
    }

    function refreshTiles() { tilesExec.run("true") }

    // start() laedt alle eingeschalteten Scripts, die noch nicht laufen (liest [Plugins] neu).
    // Aus: Fenster bleiben, wo sie sind.
    function setTilesEnabled(on) {
        tilesEnabled = on   // vorlaeufig; scheitert es, setzt das Lesen am Ende zurueck
        tilesExec.run(qdbusPrefix
            + 'kwriteconfig6 --file kwinrc --group Plugins --key ' + tilesId + 'Enabled ' + (on ? 'true' : 'false') + '; '
            + (on ? '$Q org.kde.KWin /Scripting org.kde.kwin.Scripting.start'
                  : '$Q org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript ' + tilesId)
            + ' >/dev/null 2>&1')
    }

    // Raster-Config (JSON von ConfigTiles.qml) nach kwinrc und Script neu laden;
    // start() laedt es nur, wenn es eingeschaltet ist.
    function writeTilesConfig(json) {
        tilesExec.run(qdbusPrefix
            + 'kwriteconfig6 --file kwinrc --group Script-' + tilesId + ' --key Config ' + shellQuote(json) + '; '
            + '$Q org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript ' + tilesId + ' >/dev/null 2>&1; '
            + '$Q org.kde.KWin /Scripting org.kde.kwin.Scripting.start >/dev/null 2>&1')
    }
}
