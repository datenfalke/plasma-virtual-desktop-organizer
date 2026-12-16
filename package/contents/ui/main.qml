import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    Plasmoid.icon: "virtual-desktops"

    toolTipMainText: i18n("Reorder Virtual Desktops")
    toolTipSubText: i18np("%1 virtual desktop – click to reorder",
                          "%1 virtual desktops – click to reorder",
                          kwinLogic.numberOfDesktops)

    // Kernlogik (Lesen via VirtualDesktopInfo + Anwenden via KWin-Scripting).
    // Wird von beiden Repräsentationen genutzt.
    KWinDesktops { id: kwinLogic }

    // Die Einstellungsseite (ConfigTiles.qml) uebergibt die Raster-Config ueber die
    // Widget-Config; der Dialog speichert sie, hier geht sie nach kwinrc ans KWin-Script.
    readonly property string tilesConfig: Plasmoid.configuration.tilesConfig
    onTilesConfigChanged: if (tilesConfig !== "") kwinLogic.writeTilesConfig(tilesConfig)

    preferredRepresentation: compactRepresentation

    compactRepresentation: MouseArea {
        id: compactRoot
        hoverEnabled: true
        onClicked: root.expanded = !root.expanded
        activeFocusOnTab: true

        // Senkrechte Leiste: nur das Symbol, der Name passt dort nicht hin.
        readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
        Layout.minimumWidth: vertical ? -1 : row.implicitWidth
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth

        RowLayout {
            id: row
            anchors.fill: parent
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Icon {
                readonly property real size: compactRoot.vertical ? compactRoot.width : compactRoot.height
                Layout.preferredWidth: size
                Layout.preferredHeight: size
                source: "virtual-desktops"
                active: compactRoot.containsMouse
            }
            PlasmaComponents.Label {
                visible: !compactRoot.vertical && text.length > 0
                Layout.rightMargin: Kirigami.Units.smallSpacing
                text: kwinLogic.currentName
                textFormat: Text.PlainText
            }
        }
    }

    fullRepresentation: ReorderView {
        logic: kwinLogic
        plasmoidItem: root   // fuer den Pin-Knopf (hideOnWindowDeactivate)
    }
}
