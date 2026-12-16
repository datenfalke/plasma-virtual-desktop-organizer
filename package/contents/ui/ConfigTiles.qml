import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.plasma.plasma5support as Plasma5Support

// Einstellungsseite fuer das KWin-Script de.datenfalke.fixedtiles (kwin-fixedtiles/).
// Liest kwinrc [Script-de.datenfalke.fixedtiles] Config=<JSON> (Format oben in dessen
// main.js). Gespeichert wird ueber cfg_tilesConfig: das schreibt der Dialog selbst in die
// Widget-Config, main.qml gibt es an KWinDesktops.writeTilesConfig weiter (kwinrc + Neuladen).
// Nicht direkt von hier schreiben: bei OK wird die Seite sofort zerstoert, samt laufendem Befehl.
KCM.SimpleKCM {
    id: page

    signal configurationChanged   // aktiviert Anwenden im Einstellungsdialog
    property string cfg_tilesConfig

    readonly property string scriptId: "de.datenfalke.fixedtiles"
    // Standard wie DEFAULT_FLOAT_CLASS in kwin-fixedtiles/contents/code/main.js
    readonly property string defaultFloatClass: "spectacle|emojier"

    property string floatClass: defaultFloatClass
    property string floatTitle: ""
    property bool loaded: false

    ListModel { id: screensModel }   // name, label, mode ("h"/"v"/"off"), percent (erste Kachel)
    ListModel { id: homeModel }      // cls, screen, tile (0/1)

    readonly property var screenNames: {
        const n = []
        for (let i = 0; i < screensModel.count; i++) n.push(screensModel.get(i).name)
        return n
    }

    function validRegex(s) {
        try { new RegExp(s, "i"); return true } catch (e) { return false }
    }

    function load(json) {
        let conf = {}
        try { conf = JSON.parse(json || "{}") || {} } catch (e) { conf = {} }
        const saved = conf.screens || {}
        // angeschlossene Monitore von links nach rechts, danach gespeicherte, die fehlen
        const scr = Array.prototype.slice.call(Qt.application.screens)
            .sort((a, b) => a.virtualX - b.virtualX || a.virtualY - b.virtualY)
        screensModel.clear()
        const seen = {}
        for (const s of scr) {
            const portrait = s.height > s.width
            const c = saved[s.name] || {}
            const mode = c.mode || (portrait ? "v" : "h")
            seen[s.name] = true
            screensModel.append({
                name: s.name,
                label: (s.manufacturer + " " + s.model).trim()
                       ? i18nc("monitor connector, maker and model", "%1 (%2)", s.name, (s.manufacturer + " " + s.model).trim())
                       : s.name,
                mode: mode,
                percent: Math.round(100 * (c.split || (mode === "v" ? 0.75 : 0.65)))
            })
        }
        for (const name in saved) {
            if (seen[name]) continue
            const c = saved[name]
            screensModel.append({ name: name, label: i18n("%1 (not connected)", name),
                                  mode: c.mode || "h", percent: Math.round(100 * (c.split || 0.65)) })
        }
        homeModel.clear()
        for (const r of (conf.home || [])) {
            homeModel.append({ cls: "" + (r.cls || ""), screen: "" + (r.screen || ""), tile: r.tile ? 1 : 0 })
        }
        floatClass = conf.floatClass !== undefined ? conf.floatClass : defaultFloatClass
        floatTitle = conf.floatTitle !== undefined ? conf.floatTitle : ""
        loaded = true
    }

    // vom Einstellungsdialog bei OK/Anwenden aufgerufen
    function saveConfig() {
        const conf = { screens: {}, home: [], floatClass: floatClass, floatTitle: floatTitle }
        for (let i = 0; i < screensModel.count; i++) {
            const s = screensModel.get(i)
            conf.screens[s.name] = { mode: s.mode, split: s.percent / 100 }
        }
        for (let i = 0; i < homeModel.count; i++) {
            const r = homeModel.get(i)
            if (r.cls.trim() !== "" && r.screen !== "") conf.home.push({ cls: r.cls.trim(), screen: r.screen, tile: r.tile })
        }
        cfg_tilesConfig = JSON.stringify(conf)
    }

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => {
            exec.disconnectSource(sourceName)
            page.load(("" + data["stdout"]).trim())
        }
    }

    Component.onCompleted: exec.connectSource('kreadconfig6 --file kwinrc --group Script-' + scriptId
                                              + ' --key Config # ' + Date.now())

    // FormLayout haengt Elemente, die ein Repeater nach dem ersten Layout erzeugt, ans Ende.
    // Deshalb erst nach dem Laden anlegen, und dynamische Zeilen in einen eigenen Container.
    Loader {
        active: page.loaded
        sourceComponent: formComponent
    }

    Component {
        id: formComponent

        Kirigami.FormLayout {
            QQC2.Label {
                Layout.fillWidth: true
                Layout.maximumWidth: Kirigami.Units.gridUnit * 30
                wrapMode: Text.WordWrap
                text: i18n("Every monitor gets two fixed tiles, the same on every virtual desktop. Each window sits in exactly one tile; drag it into another tile to move it there. Switch the fixed tiles on or off in the widget's popup.")
            }

            Kirigami.Separator {
                Kirigami.FormData.isSection: true
                Kirigami.FormData.label: i18n("Monitors")
            }

            Repeater {
                model: screensModel
                delegate: RowLayout {
                    id: screenRow
                    required property int index
                    required property string label
                    required property string mode
                    required property int percent
                    Kirigami.FormData.label: screenRow.label + ":"

                    QQC2.ComboBox {
                        textRole: "text"
                        valueRole: "value"
                        model: [
                            { text: i18n("Side by side"), value: "h" },
                            { text: i18n("Stacked"), value: "v" },
                            { text: i18n("No tiles"), value: "off" }
                        ]
                        Component.onCompleted: currentIndex = indexOfValue(screenRow.mode)
                        onActivated: {
                            screensModel.setProperty(screenRow.index, "mode", currentValue)
                            page.configurationChanged()
                        }
                    }
                    QQC2.SpinBox {
                        enabled: screenRow.mode !== "off"
                        from: 15
                        to: 85
                        stepSize: 5
                        value: screenRow.percent
                        textFromValue: (v) => i18nc("split between the first and second tile in percent", "%1 : %2", v, 100 - v)
                        onValueModified: {
                            screensModel.setProperty(screenRow.index, "percent", value)
                            page.configurationChanged()
                        }
                        QQC2.ToolTip.text: i18n("Size of the left (or top) tile and the right (or bottom) tile, in percent")
                        QQC2.ToolTip.visible: hovered
                        QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                }
            }

            Kirigami.Separator {
                Kirigami.FormData.isSection: true
                Kirigami.FormData.label: i18n("Start Tiles")
            }

            QQC2.Label {
                Layout.fillWidth: true
                Layout.maximumWidth: Kirigami.Units.gridUnit * 30
                wrapMode: Text.WordWrap
                text: i18n("New windows of a program open in its tile; all other windows open in the first tile of the monitor they appear on. The program is matched by a part of its window class, e.g. konsole. After you move a window by hand, the program opens there until the tiles are reloaded.")
            }

            ColumnLayout {
                Layout.fillWidth: true
                Repeater {
                    model: homeModel
                    delegate: RowLayout {
                        id: homeRow
                        required property int index
                        required property string cls
                        required property string screen
                        required property int tile

                        QQC2.TextField {
                            text: homeRow.cls
                            placeholderText: i18n("Window class")
                            onTextEdited: {
                                homeModel.setProperty(homeRow.index, "cls", text)
                                page.configurationChanged()
                            }
                        }
                        QQC2.ComboBox {
                            // gespeicherter Monitor, der gerade fehlt, bleibt waehlbar (steht in screensModel)
                            model: page.screenNames
                            currentIndex: page.screenNames.indexOf(homeRow.screen)
                            onActivated: {
                                homeModel.setProperty(homeRow.index, "screen", currentText)
                                page.configurationChanged()
                            }
                        }
                        QQC2.ComboBox {
                            model: [i18n("Tile 1 (left or top)"), i18n("Tile 2 (right or bottom)")]
                            currentIndex: homeRow.tile
                            onActivated: {
                                homeModel.setProperty(homeRow.index, "tile", currentIndex)
                                page.configurationChanged()
                            }
                        }
                        QQC2.ToolButton {
                            icon.name: "list-remove"
                            display: QQC2.AbstractButton.IconOnly
                            text: i18n("Remove")
                            onClicked: {
                                homeModel.remove(homeRow.index)
                                page.configurationChanged()
                            }
                            QQC2.ToolTip.text: text
                            QQC2.ToolTip.visible: hovered
                            QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                        }
                    }
                }
            }

            QQC2.Button {
                icon.name: "list-add"
                text: i18n("Add Start Tile")
                enabled: page.screenNames.length > 0
                onClicked: {
                    homeModel.append({ cls: "", screen: page.screenNames[0], tile: 0 })
                    page.configurationChanged()
                }
            }

            Kirigami.Separator {
                Kirigami.FormData.isSection: true
                Kirigami.FormData.label: i18n("Floating Windows")
            }

            QQC2.TextField {
                Kirigami.FormData.label: i18n("Window classes:")
                Layout.fillWidth: true
                text: page.floatClass
                onTextEdited: {
                    page.floatClass = text
                    page.configurationChanged()
                }
            }
            QQC2.TextField {
                Kirigami.FormData.label: i18n("Window titles:")
                Layout.fillWidth: true
                text: page.floatTitle
                onTextEdited: {
                    page.floatTitle = text
                    page.configurationChanged()
                }
            }
            QQC2.Label {
                Layout.fillWidth: true
                Layout.maximumWidth: Kirigami.Units.gridUnit * 30
                wrapMode: Text.WordWrap
                color: page.validRegex(page.floatClass) && page.validRegex(page.floatTitle)
                       ? Kirigami.Theme.textColor : Kirigami.Theme.negativeTextColor
                text: page.validRegex(page.floatClass) && page.validRegex(page.floatTitle)
                      ? i18n("Matching windows are not tiled. Regular expressions, case-insensitive, e.g. keepassxc|spectacle. Dialogs, popups and KWin's own windows are never tiled.")
                      : i18n("Invalid regular expression — the default is used instead.")
            }

            Kirigami.Separator {
                Kirigami.FormData.isSection: true
                Kirigami.FormData.label: i18n("Usage")
            }

            QQC2.Label {
                Layout.fillWidth: true
                Layout.maximumWidth: Kirigami.Units.gridUnit * 30
                wrapMode: Text.WordWrap
                text: i18n("Meta+Left / Meta+Right: move the window to the previous or next tile. Meta+Up / Meta+Down: switch between the windows in a tile. Meta+F: float the window or snap it back. Dragging a window's inner edge moves the split until the tiles are reloaded. Change the shortcuts in System Settings under Shortcuts → KWin.")
            }
        }
    }
}
