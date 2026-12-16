// de.datenfalke.fixedtiles — KWin-Script (Plasma 6, Wayland)
//
// Festes Raster pro Monitor, unabhaengig von der Arbeitsflaeche. Jedes normale
// Fenster gehoert zu genau einer Kachel (Monitorname + Index) und wird immer auf
// deren Geometrie gesetzt. Die Zuordnung aendert nur der Nutzer (Ziehen, Kuerzel).
// Faellt ein Monitor weg, bleibt die Zuordnung bestehen; kommt er zurueck, sitzen
// die Fenster wieder in ihrer Kachel. KWins eigenes Kacheln wird nicht benutzt.
//
// Einstellungen: kwinrc [Script-de.datenfalke.fixedtiles] Config=<JSON>, geschrieben
// von der Einstellungsseite des Widgets (ConfigTiles.qml), das das Script danach neu laedt:
//   {"screens": {"DP-3": {"mode": "h"|"v"|"off", "split": 0.65}, ...},
//    "home": [{"cls": "konsole", "screen": "DP-3", "tile": 1}, ...],
//    "floatClass": "<RegExp>", "floatTitle": "<RegExp>"}
// Fehlt etwas, gilt der Standard: quer 65/35 nebeneinander, hochkant 75/25 uebereinander.
//
// Log:  journalctl --user -b -o cat _COMM=kwin_wayland | grep '^FT'

var MIN_SPLIT = 0.15;   // kleinster Anteil einer Kachel beim Ziehen der Trennlinie
var SETTLE_MS = 1500;   // nach Monitorwechsel warten, bis KWin fertig geschoben hat
// Technisch bedingt immer frei: KWins eigene Fenster, Absturzdialog, unsichtbare
// Zwischenablage-Helfer von wl-clipboard.
var ALWAYS_FLOAT = /^kwin|crashreporter|wl-paste|wl-copy/i;
// Standard fuer floatClass; derselbe Wert steht in ConfigTiles.qml (defaultFloatClass).
var DEFAULT_FLOAT_CLASS = "spectacle|emojier";

var CONF = readConf();
var FLOAT_CLASS = regex(CONF.floatClass, DEFAULT_FLOAT_CLASS);
var FLOAT_TITLE = regex(CONF.floatTitle, "");
var LAYOUT = {};  // Monitorname -> [[x, y, breite, hoehe], ...] in Anteilen, oder null (kein Raster)

var slots = {};   // internalId -> {out, idx}
var last = {};    // Fensterklasse -> {out, idx}, zuletzt von Hand gewaehlt
var timer = null;

function log(m) { print("FT " + m); }
function name(w) { return String(w.resourceClass) + " '" + String(w.caption).substring(0, 30) + "'"; }

function readConf() {
    try {
        var c = JSON.parse(String(readConfig("Config", "{}")));
        if (c && typeof c === "object") return c;
    } catch (e) {
        log("Config unlesbar, nehme Standard: " + e);
    }
    return {};
}
// Leer = nichts ausnehmen; ungueltig = Standard (sonst wuerde das Script gar nicht laufen).
function regex(src, fallback) {
    if (src === undefined) src = fallback;
    if (!src) return null;
    try { return new RegExp(src, "i"); }
    catch (e) { log("ungueltiger Ausdruck " + src + ": " + e); return fallback ? new RegExp(fallback, "i") : null; }
}
function split(mode, v) {
    return mode === "h" ? [[0, 0, v, 1], [v, 0, 1 - v, 1]] : [[0, 0, 1, v], [0, v, 1, 1 - v]];
}
// Kacheln eines Monitors (Output-Objekt); null = Monitor ohne Raster.
function tiles(out) {
    if (!(out.name in LAYOUT)) {
        var c = (CONF.screens && CONF.screens[out.name]) || {}, g = out.geometry;
        var mode = c.mode || (g.width >= g.height ? "h" : "v");
        var v = c.split || (mode === "h" ? 0.65 : 0.75);
        LAYOUT[out.name] = mode === "off" ? null : split(mode, Math.min(Math.max(v, MIN_SPLIT), 1 - MIN_SPLIT));
    }
    return LAYOUT[out.name];
}
function screen(n) {
    var s = workspace.screens;
    for (var i = 0; i < s.length; i++) if (s[i].name === n) return s[i];
    return null;
}
function rect(out, idx) {
    var a = workspace.clientArea(KWin.MaximizeArea, out, workspace.currentDesktop), t = tiles(out)[idx];
    var x1 = a.x + Math.round(t[0] * a.width), y1 = a.y + Math.round(t[1] * a.height);
    var x2 = a.x + Math.round((t[0] + t[2]) * a.width), y2 = a.y + Math.round((t[1] + t[3]) * a.height);
    return { x: x1, y: y1, width: x2 - x1, height: y2 - y1 };
}
function managed(w) {
    // Fenster ohne Klasse sind KWins eigene (Fenstermenue u. a., InternalWindow): NIE anfassen,
    // setMaximize darauf hat KWin am 2026-11-17 zum Absturz gebracht.
    var cls = String(w && w.resourceClass), cap = String(w && w.caption);
    return w && cls && w.normalWindow && !w.popupWindow && !w.transient &&
        w.resizeable && w.moveable && !w.specialWindow && !ALWAYS_FLOAT.test(cls) &&
        !(FLOAT_CLASS && FLOAT_CLASS.test(cls)) && !(FLOAT_TITLE && FLOAT_TITLE.test(cap));
}
// Kachel unter einem Punkt; Punkt auf der Leiste zaehlt zur naechsten Kachel.
function pick(p) {
    var s = workspace.screens;
    for (var i = 0; i < s.length; i++) {
        var g = s[i].geometry, t = tiles(s[i]);
        if (!t || p.x < g.x || p.x >= g.x + g.width || p.y < g.y || p.y >= g.y + g.height) continue;
        var a = workspace.clientArea(KWin.MaximizeArea, s[i], workspace.currentDesktop);
        var x = Math.min(Math.max(p.x, a.x), a.x + a.width - 1), y = Math.min(Math.max(p.y, a.y), a.y + a.height - 1);
        for (var k = 0; k < t.length; k++) {
            var r = rect(s[i], k);
            if (x >= r.x && x < r.x + r.width && y >= r.y && y < r.y + r.height) return { out: s[i].name, idx: k };
        }
    }
    return null;
}
function place(w) {
    var s = slots[w.internalId];
    if (!s || w.move || w.resize) return;
    var out = screen(s.out);
    if (!out || !tiles(out)) return;        // Monitor gerade weg: Zuordnung bleibt, spaeter erneut
    if (w.fullScreen) { if (w.output !== out) workspace.sendClientToScreen(w, out); return; }
    var r = rect(out, s.idx), g = w.frameGeometry;
    if (w.tile) w.tile = null;
    if (g.x === r.x && g.y === r.y && g.width === r.width && g.height === r.height) return;
    if (w.maximizeMode !== 0) w.setMaximize(false, false);
    w.frameGeometry = r;
}
function placeAll() {
    var wl = workspace.windowList();
    for (var i = 0; i < wl.length; i++) place(wl[i]);
}
function assign(w, s, why) {
    slots[w.internalId] = s;
    log(why + " " + name(w) + " -> " + s.out + "/" + s.idx);
    place(w);
}
function center(w) {
    var g = w.frameGeometry;
    return { x: g.x + g.width / 2, y: g.y + g.height / 2 };
}
// Startkachel: zuletzt von Hand gewaehlte Kachel der Klasse, sonst Regel aus der
// Config (Teilstring der Klasse, klein), sonst grosse Kachel des Monitors, auf dem
// KWin das Fenster oeffnet.
function home(w) {
    var c = String(w.resourceClass).toLowerCase(), rules = CONF.home || [];
    if (last[c]) return last[c];
    for (var i = 0; i < rules.length; i++) {
        var r = rules[i], out = r.cls && screen(r.screen);
        if (out && tiles(out) && c.indexOf(String(r.cls).toLowerCase()) >= 0)
            return { out: r.screen, idx: r.tile ? 1 : 0 };
    }
    return (w.output && tiles(w.output)) ? { out: w.output.name, idx: 0 } : null;
}
// Fenster wurde mit der Maus in der Groesse geaendert: seine innere Kante ist die neue
// Trennlinie dieses Monitors, fuer alle Fenster und Arbeitsflaechen.
// ponytail: gilt bis zum Neuladen des Scripts (Scripts koennen keine Config schreiben);
// dauerhaft = Wert aus dem Log in den Widget-Einstellungen eintragen.
function resplit(w) {
    var s = slots[w.internalId], out = screen(s.out), t = out && tiles(out);
    if (t) {
        var a = workspace.clientArea(KWin.MaximizeArea, out, workspace.currentDesktop), g = w.frameGeometry;
        var horiz = t[1][0] > 0;   // Kacheln nebeneinander, sonst uebereinander
        var edge = horiz ? ((s.idx === 0 ? g.x + g.width : g.x) - a.x) / a.width
                         : ((s.idx === 0 ? g.y + g.height : g.y) - a.y) / a.height;
        var v = Math.round(Math.min(Math.max(edge, MIN_SPLIT), 1 - MIN_SPLIT) * 1000) / 1000;
        LAYOUT[s.out] = split(horiz ? "h" : "v", v);
        log("teilung " + s.out + " = " + v);
    }
    placeAll();
}
// Durch die Fenster blaettern, die auf dieser Arbeitsflaeche in derselben Kachel liegen.
function cycle(d) {
    var a = workspace.activeWindow;
    var s = (a && slots[a.internalId]) || pick(workspace.cursorPos);
    if (!s) return;
    var wl = workspace.windowList(), stack = [];
    for (var i = 0; i < wl.length; i++) {
        var w = wl[i], t = slots[w.internalId];
        if (!t || t.out !== s.out || t.idx !== s.idx || w.minimized) continue;
        if (w.onAllDesktops || w.desktops.indexOf(workspace.currentDesktop) >= 0) stack.push(w);
    }
    if (stack.length < 2 && stack[0] === a) return;
    if (!stack.length) return;
    stack.sort(function (x, y) { return String(x.internalId) < String(y.internalId) ? -1 : 1; });
    var pos = stack.indexOf(a);          // -1: aktives Fenster ist nicht in der Kachel
    workspace.activeWindow = stack[(pos + d + stack.length) % stack.length];
}
function hook(w, existing) {
    if (!managed(w)) return;
    // Beim Scriptstart bleiben Fenster, wo sie sind; neue Fenster gehen in ihre Startkachel.
    var s = existing ? (pick(center(w)) || home(w)) : home(w);
    if (!s) return;
    assign(w, s, existing ? "uebernommen" : "neu");
    var resizing = false;
    w.interactiveMoveResizeStarted.connect(function () { resizing = w.resize; });
    w.interactiveMoveResizeFinished.connect(function () {
        if (!slots[w.internalId]) return;
        if (resizing) { resplit(w); return; }
        var n = pick(workspace.cursorPos) || pick(center(w));
        if (!n) return;
        last[String(w.resourceClass).toLowerCase()] = n;
        assign(w, n, "gezogen");
    });
    w.outputChanged.connect(function () { place(w); });
    w.tileChanged.connect(function () { if (w.tile) place(w); });
    w.fullScreenChanged.connect(function () { place(w); });
}
// Aktives Fenster eine Kachel weiter/zurueck, ueber alle Monitore von links nach rechts.
function step(d) {
    var w = workspace.activeWindow;
    if (!w || !slots[w.internalId]) return;
    var scr = Array.prototype.slice.call(workspace.screens), all = [];
    scr.sort(function (a, b) { return a.geometry.x - b.geometry.x || a.geometry.y - b.geometry.y; });
    for (var i = 0; i < scr.length; i++) {
        var t = tiles(scr[i]);
        if (t) for (var k = 0; k < t.length; k++) all.push({ out: scr[i].name, idx: k });
    }
    if (!all.length) return;
    var cur = slots[w.internalId], pos = 0;
    for (var j = 0; j < all.length; j++) if (all[j].out === cur.out && all[j].idx === cur.idx) pos = j;
    var n = all[(pos + d + all.length) % all.length];
    last[String(w.resourceClass).toLowerCase()] = n;
    assign(w, n, "kuerzel");
}
function toggleFloat() {
    var w = workspace.activeWindow;
    if (!w) return;
    if (slots[w.internalId]) {
        delete slots[w.internalId];
        log("frei " + name(w));
        // sichtbare Rueckmeldung: Fenster auf 70 % verkleinern und mittig lassen
        var g = w.frameGeometry;
        w.frameGeometry = { x: Math.round(g.x + g.width * 0.15), y: Math.round(g.y + g.height * 0.15),
                            width: Math.round(g.width * 0.7), height: Math.round(g.height * 0.7) };
    }
    else { var s = pick(center(w)); if (s) assign(w, s, "eingefangen"); }
}

var wl = workspace.windowList();
for (var i = 0; i < wl.length; i++) hook(wl[i], true);
// Monitor oder Leiste hat sich geaendert: warten, bis Ruhe ist, dann alle Fenster setzen.
function settle() {
    if (!timer) {
        timer = new QTimer();
        timer.singleShot = true;
        timer.interval = SETTLE_MS;
        timer.timeout.connect(function () { log("monitore/leiste geaendert, setze alle Fenster"); placeAll(); });
    }
    timer.start();
}
workspace.windowAdded.connect(function (w) { if (w.dock) settle(); else hook(w, false); });
workspace.windowRemoved.connect(function (w) { delete slots[w.internalId]; });
workspace.screensChanged.connect(settle);
// Wayland: Fenster auf nicht sichtbaren Arbeitsflaechen uebernehmen eine neue Groesse
// erst, wenn sie gezeigt werden. Beim Wechsel deshalb nachsetzen (tut nichts, wenn es passt).
workspace.currentDesktopChanged.connect(placeAll);
// Aktionsnamen wie in fixed-tiles 1.x: vorhandene Kuerzel in kglobalshortcutsrc gelten weiter.
// KWin-JS-Scripts haben kein i18n, daher englische Beschreibungen.
registerShortcut("FixedTilesNext", "Fixed tiles: move window to the next tile", "Meta+Right", function () { step(1); });
registerShortcut("FixedTilesPrev", "Fixed tiles: move window to the previous tile", "Meta+Left", function () { step(-1); });
registerShortcut("FixedTilesCycleNext", "Fixed tiles: next window in this tile", "Meta+Up", function () { cycle(1); });
registerShortcut("FixedTilesCyclePrev", "Fixed tiles: previous window in this tile", "Meta+Down", function () { cycle(-1); });
registerShortcut("FixedTilesFloat", "Fixed tiles: float / snap window", "Meta+F", toggleFloat);
log("gestartet, " + Object.keys(slots).length + " Fenster im Raster");
