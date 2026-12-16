import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasmoid

Item {
    id: view

    property var logic          // KWinDesktops-Instanz
    property var plasmoidItem   // Root-PlasmoidItem (fuer Pin / hideOnWindowDeactivate)

    Layout.minimumWidth: Kirigami.Units.gridUnit * 14
    Layout.minimumHeight: Kirigami.Units.gridUnit * 16
    Layout.preferredWidth: Kirigami.Units.gridUnit * 16
    Layout.preferredHeight: Kirigami.Units.gridUnit * 24

    property bool dirty: false        // ungespeicherte Drags vorhanden
    property bool conflict: false     // externe Aenderung der Desktop-Anzahl
    property int editIndex: -1        // Zeile, deren Name gerade bearbeitet wird
    readonly property int maxDesktops: 25  // fest in KWin (VirtualDesktopManager::maximum), createDesktop ignoriert mehr stumm
    property int pendingNewAfter: -1  // Anzahl vor createDesktop -> neuen Desktop dann umbenennen

    ListModel { id: localModel }

    // Entprellt: VDI meldet beim Start/Aendern jeden Desktop einzeln (ids + names), und
    // jeder rebuild() erzeugt alle Delegates neu -> sonst sekundenlang blockierte GUI.
    Timer {
        id: rebuildDebounce
        interval: 50
        // nicht waehrend der Namensbearbeitung (wuerde das Eingabefeld neu erzeugen);
        // commit/cancelRename holen es nach
        onTriggered: if (!view.dirty && view.editIndex < 0) view.rebuild()
    }

    function rebuild() {
        // Auswahl-Index merken: nach Apply steht der bewegte Desktop genau an dem
        // Index, an den der Nutzer ihn gezogen hat.
        const keepIndex = deskList.currentIndex
        localModel.clear()
        const desks = logic.readDesktops()
        for (let i = 0; i < desks.length; i++) {
            localModel.append({
                desktopId: desks[i].id,
                name: desks[i].name !== "" ? desks[i].name : i18n("Desktop %1", i + 1)
            })
        }
        dirty = false
        conflict = false
        if (keepIndex >= 0 && localModel.count > 0) {
            deskList.currentIndex = Math.min(keepIndex, localModel.count - 1)
        }
        if (editIndex >= localModel.count) editIndex = -1
        // createDesktop haengt hinten an; sobald er da ist: auswaehlen + Namen bearbeiten
        if (pendingNewAfter >= 0 && desks.length > pendingNewAfter) {
            pendingNewAfter = -1
            selectRow(localModel.count - 1)
            editIndex = localModel.count - 1
        }
    }

    function addDesktop() {
        if (dirty || localModel.count >= maxDesktops) return
        pendingNewAfter = localModel.count
        logic.createDesktop(localModel.count, i18n("Desktop %1", localModel.count + 1))
    }

    function startRename(i) {
        if (i < 0 || i >= localModel.count) return
        selectRow(i)
        editIndex = i
    }

    function commitRename(text) {
        const i = editIndex
        editIndex = -1
        deskList.forceActiveFocus()
        rebuildDebounce.restart()
        const name = ("" + text).trim()
        if (i < 0 || i >= localModel.count || name === "" || name === localModel.get(i).name) return
        localModel.setProperty(i, "name", name)   // sofort sichtbar, auch bei offenen Drags
        logic.renameDesktop(localModel.get(i).desktopId, name)
    }

    function cancelRename() {
        editIndex = -1
        deskList.forceActiveFocus()
        rebuildDebounce.restart()
    }

    function currentDesktopIndex() {
        const cur = "" + logic.currentDesktop
        for (let i = 0; i < localModel.count; i++) {
            if (localModel.get(i).desktopId === cur) return i
        }
        return 0
    }

    // Beim Oeffnen (Klick oder globaler Tastenkuerzel): Fokus in die Liste,
    // Auswahl auf den aktuellen Desktop -> sofort per Tastatur bedienbar.
    function focusList() {
        deskList.currentIndex = currentDesktopIndex()
        deskList.positionViewAtIndex(deskList.currentIndex, ListView.Contain)
        deskList.forceActiveFocus()
    }

    function selectRow(i) {
        if (localModel.count === 0) return
        deskList.currentIndex = Math.max(0, Math.min(i, localModel.count - 1))
        deskList.positionViewAtIndex(deskList.currentIndex, ListView.Contain)
    }

    function moveSelected(delta) {
        const from = deskList.currentIndex
        const to = from + delta
        if (from < 0 || to < 0 || to >= localModel.count) return
        localModel.move(from, to, 1)
        dirty = true
        selectRow(to)
    }

    function switchToSelected() {
        if (deskList.currentIndex < 0 || deskList.currentIndex >= localModel.count) return
        logic.switchTo(localModel.get(deskList.currentIndex).desktopId)
        // Wie ein Umschalter: nach dem Wechsel schliessen, ausser das Popup ist angepinnt.
        if (plasmoidItem && plasmoidItem.hideOnWindowDeactivate) plasmoidItem.expanded = false
    }

    function apply() {
        if (!dirty || conflict) return
        let ids = []
        for (let i = 0; i < localModel.count; i++) {
            ids.push(localModel.get(i).desktopId)
        }
        statusLabel.text = i18n("Applying…")
        logic.applyOrder(ids)
    }

    function reset() {
        rebuild()
        statusLabel.text = ""
    }

    Component.onCompleted: {
        rebuild()
        if (plasmoidItem && plasmoidItem.expanded) focusList()
    }

    Connections {
        target: view.plasmoidItem
        function onExpandedChanged() {
            if (!view.plasmoidItem.expanded) return
            view.logic.refreshOrder()   // externe Umsortierung kommt ohne Signal -> onOrderChanged
            view.logic.refreshTiles()   // Schalter koennte in den Systemeinstellungen geaendert worden sein
            view.focusList()
        }
    }

    Connections {
        target: view.logic
        function onDesktopIdsChanged() {
            if (view.dirty) view.conflict = true
            else rebuildDebounce.restart()
        }
        function onDesktopNamesChanged() { rebuildDebounce.restart() }
        function onOrderChanged() { rebuildDebounce.restart() }
        function onApplyFinished(ok, message) {
            if (ok) {
                statusLabel.text = i18n("Order applied live.")
                view.rebuild()
            } else {
                statusLabel.text = i18n("Error: %1", message)
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Heading {
                level: 3
                text: i18n("Virtual Desktops")
                Layout.fillWidth: true
                elide: Text.ElideRight
            }

            PlasmaComponents.ToolButton {
                id: addButton
                icon.name: "list-add"
                enabled: !view.dirty && localModel.count < view.maxDesktops
                onClicked: view.addDesktop()
                display: PlasmaComponents.AbstractButton.IconOnly
                text: i18n("Add virtual desktop (Ctrl+N)")
                QQC2.ToolTip.text: addButton.text
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            }

            PlasmaComponents.ToolButton {
                id: pinButton
                icon.name: "window-pin"
                checkable: true
                // Pin an  -> Popup bleibt offen (hideOnWindowDeactivate = false)
                checked: view.plasmoidItem ? !view.plasmoidItem.hideOnWindowDeactivate : false
                onToggled: if (view.plasmoidItem) view.plasmoidItem.hideOnWindowDeactivate = !checked
                display: PlasmaComponents.AbstractButton.IconOnly
                QQC2.ToolTip.text: pinButton.checked ? i18n("Pinned — the popup stays open") : i18n("Pin to keep the popup open")
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            }
        }

        PlasmaComponents.Label {
            Layout.fillWidth: true
            text: i18n("Drag or Ctrl+↑/↓ to reorder · double-click or Enter to switch · F2 to rename")
            opacity: 0.6
            font: Kirigami.Theme.smallFont
            wrapMode: Text.WordWrap
        }

        PlasmaComponents.Label {
            visible: view.conflict
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Kirigami.Theme.negativeTextColor
            text: i18n("The desktops changed externally — please reset.")
        }

        QQC2.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            ListView {
                id: deskList
                model: localModel
                spacing: 0
                activeFocusOnTab: true
                keyNavigationEnabled: false   // komplett ueber Keys.onPressed (s.u.)

                // Tastatur: ↑/↓ Home/End waehlen, Strg(oder Alt)+↑/↓ verschiebt,
                // Enter wechselt, Strg+Enter/Strg+S wendet an, Strg+Z setzt zurueck, Esc schliesst.
                Keys.onPressed: (event) => {
                    if (view.editIndex >= 0) return   // Tasten gehoeren dem Namensfeld
                    const mod = event.modifiers & (Qt.ControlModifier | Qt.AltModifier)
                    const ctrl = event.modifiers & Qt.ControlModifier
                    switch (event.key) {
                    case Qt.Key_Up:
                        if (mod) view.moveSelected(-1); else view.selectRow(currentIndex - 1)
                        break
                    case Qt.Key_Down:
                        if (mod) view.moveSelected(1); else view.selectRow(currentIndex + 1)
                        break
                    case Qt.Key_Home:
                        view.selectRow(0)
                        break
                    case Qt.Key_End:
                        view.selectRow(count - 1)
                        break
                    case Qt.Key_Return:
                    case Qt.Key_Enter:
                        if (ctrl) view.apply(); else view.switchToSelected()
                        break
                    case Qt.Key_S:
                        if (!ctrl) return
                        view.apply()
                        break
                    case Qt.Key_Z:
                        if (!ctrl) return
                        view.reset()
                        break
                    case Qt.Key_F2:
                        view.startRename(currentIndex)
                        break
                    case Qt.Key_N:
                        if (!ctrl) return
                        view.addDesktop()
                        break
                    case Qt.Key_Escape:
                        if (view.plasmoidItem) view.plasmoidItem.expanded = false
                        break
                    default:
                        return
                    }
                    event.accepted = true
                }
                // sanfte Animation der ausweichenden Eintraege beim Umsortieren
                moveDisplaced: Transition {
                    YAnimator {
                        duration: Kirigami.Units.longDuration
                        easing.type: Easing.InOutQuad
                    }
                }

                // Direkter Delegate = Wrapper-Item (hat Model-Kontext: index/name/desktopId).
                // Der gezogene "listItem" ist das ItemDelegate-KIND davon (laut Drag-Doku noetig).
                delegate: Item {
                    id: wrapper

                    required property int index
                    required property string desktopId
                    required property string name

                    width: deskList.width
                    height: listItem.height

                    readonly property bool isCurrent: ("" + view.logic.currentDesktop) === wrapper.desktopId
                    // per Tastatur ausgewaehlte Zeile (nur sichtbar, solange die Liste den Fokus hat)
                    readonly property bool isSelected: wrapper.ListView.isCurrentItem && deskList.activeFocus
                    readonly property bool isEditing: view.editIndex === wrapper.index

                    // Kind des Delegates = der gezogene "listItem" (laut Drag-Doku noetig)
                    Item {
                        id: listItem
                        width: wrapper.width
                        height: rowLayout.implicitHeight + Kirigami.Units.smallSpacing * 2

                        // ListItemDragHandle nutzt listItem.hovered fuer die Griff-Deckkraft
                        property bool hovered: rowMouse.containsMouse

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 1
                            radius: Kirigami.Units.smallSpacing
                            color: Kirigami.Theme.highlightColor
                            opacity: wrapper.isCurrent ? 0.25 : (listItem.hovered ? 0.10 : 0.0)
                        }

                        // Fokus-Rahmen fuer die Tastatur-Auswahl
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 1
                            radius: Kirigami.Units.smallSpacing
                            color: "transparent"
                            border.width: 2
                            border.color: Kirigami.Theme.highlightColor
                            visible: wrapper.isSelected
                        }

                        // Doppelklick -> zu diesem Desktop wechseln. Liegt UNTER der RowLayout;
                        // der Drag-Griff (preventStealing) hat Vorrang, die Labels akzeptieren keine
                        // Klicks -> der Klick auf den Namen landet hier.
                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton
                            onClicked: deskList.currentIndex = wrapper.index
                            onDoubleClicked: view.logic.switchTo(wrapper.desktopId)
                        }

                        RowLayout {
                            id: rowLayout
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Kirigami.Units.smallSpacing
                            anchors.rightMargin: Kirigami.Units.smallSpacing
                            spacing: Kirigami.Units.smallSpacing

                            Kirigami.ListItemDragHandle {
                                listItem: listItem
                                listView: deskList
                                onMoveRequested: (oldIndex, newIndex) => {
                                    localModel.move(oldIndex, newIndex, 1)
                                    view.dirty = true
                                }
                            }

                            PlasmaComponents.Label {
                                visible: !wrapper.isEditing
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: (wrapper.index + 1) + ".  " + wrapper.name
                                font.bold: wrapper.isCurrent
                            }

                            PlasmaComponents.TextField {
                                id: nameField
                                visible: wrapper.isEditing
                                Layout.fillWidth: true
                                onVisibleChanged: if (visible) {
                                    text = wrapper.name
                                    selectAll()
                                    forceActiveFocus()
                                }
                                onAccepted: view.commitRename(text)
                                Keys.onEscapePressed: view.cancelRename()
                                // Klick woanders hin = uebernehmen (Esc setzt editIndex vorher zurueck)
                                onActiveFocusChanged: if (!activeFocus && wrapper.isEditing) view.commitRename(text)
                            }

                            PlasmaComponents.Label {
                                visible: wrapper.isCurrent && !wrapper.isEditing
                                text: i18nc("Marks the currently active virtual desktop", "(current)")
                                opacity: 0.7
                            }

                            PlasmaComponents.ToolButton {
                                id: renameButton
                                visible: !wrapper.isEditing
                                // eigenes hovered mitpruefen: ueber dem Knopf meldet rowMouse kein Hover
                                opacity: (listItem.hovered || hovered || wrapper.isSelected) ? 1 : 0
                                icon.name: "edit-rename"
                                display: PlasmaComponents.AbstractButton.IconOnly
                                // nicht hoeher als die Textzeile, sonst wachsen alle Zeilen
                                Layout.preferredHeight: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing
                                Layout.preferredWidth: Layout.preferredHeight
                                text: i18n("Rename (F2)")
                                onClicked: view.startRename(wrapper.index)
                                QQC2.ToolTip.text: renameButton.text
                                QQC2.ToolTip.visible: hovered
                                QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                            }
                        }
                    }
                }
            }
        }

        PlasmaComponents.Label {
            id: statusLabel
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            opacity: 0.85
            text: ""
        }

        // Festes Fensterraster (KWin-Script, nur wenn installiert)
        RowLayout {
            visible: view.logic.tilesInstalled
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            PlasmaComponents.Switch {
                Layout.fillWidth: true
                text: i18n("Fixed window tiles")
                checked: view.logic.tilesEnabled
                onToggled: view.logic.setTilesEnabled(checked)
            }

            PlasmaComponents.ToolButton {
                id: tilesConfigButton
                icon.name: "configure"
                display: PlasmaComponents.AbstractButton.IconOnly
                text: i18n("Set up fixed tiles…")
                onClicked: Plasmoid.internalAction("configure").trigger()
                QQC2.ToolTip.text: tilesConfigButton.text
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            PlasmaComponents.Button {
                text: i18nc("@action:button", "Reset")
                icon.name: "edit-undo"
                enabled: view.dirty || view.conflict
                onClicked: view.reset()
            }

            Item { Layout.fillWidth: true }

            PlasmaComponents.Button {
                text: i18nc("@action:button", "Apply")
                icon.name: "dialog-ok-apply"
                enabled: view.dirty && !view.conflict
                onClicked: view.apply()
            }
        }
    }
}
