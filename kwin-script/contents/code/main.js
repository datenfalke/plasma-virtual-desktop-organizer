// Shared windows (on several or all desktops) keep one geometry on every desktop.
// KWin 6.4+ keeps tile layouts per desktop, so a tiled shared window would otherwise
// jump to a different size/position/screen whenever the current desktop changes.
// KWin applies the per-desktop tile synchronously right after currentDesktopChanged;
// geometry changes inside that window are undone, all others are remembered.
// ponytail: time-window heuristic; a real move within SWITCH_MS of a switch is undone.
var SWITCH_MS = 300;
var saved = {};
var switchedAt = 0;

function isShared(w) { return w.normalWindow && (w.onAllDesktops || w.desktops.length > 1); }

function onGeometry(w) {
    var key = "" + w.internalId, r = saved[key], g = w.frameGeometry;
    if (r && isShared(w) && Date.now() - switchedAt < SWITCH_MS) {
        if (Math.abs(g.x - r.x) + Math.abs(g.y - r.y) + Math.abs(g.width - r.width) + Math.abs(g.height - r.height) >= 1)
            w.frameGeometry = r;
        return;
    }
    saved[key] = {x: g.x, y: g.y, width: g.width, height: g.height};
}

function track(w) {
    onGeometry(w);
    w.frameGeometryChanged.connect(function () { onGeometry(w); });
}

workspace.windowList().forEach(track);
workspace.windowAdded.connect(track);
workspace.windowRemoved.connect(function (w) { delete saved["" + w.internalId]; });
workspace.currentDesktopChanged.connect(function () { switchedAt = Date.now(); });
