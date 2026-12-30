import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls
import QGroundControl.PlanView

import Iteragri.UI

/// "Penyemprotan" menu of the Plan view (slides in from the right; replaces QGC's right panel).
///
///   Misi      spray template only: an empty plan gets one "Buat rencana baru" button (takeoff,
///             spray area, land); then the spray summary, the takeoff altitude and the spray
///             editor (data lahan, parameter semprot, zona larangan), all in one scrolling page.
///             QGC's plan info, defaults, mission item list and transform panels are not shown.
///   Geofence  only QGC's geofence editor.
///   Rally     only QGC's rally point editor.
///   bottom    status of the whole plan (file, drone). Open / save / upload / clear are the
///             buttons at the top right of the Plan view (PlanToolBarIndicators).
Item {
    id: root

    required property var editorMap
    required property var planMasterController

    property int  editingLayer:  PlanEditLayers.layerMission
    property bool open:          false
    /// Editor = the plan on the drone (PlanView.planMatchesDrone)
    property bool planMatchesDrone: false

    signal editingLayerChangeRequested(int layer)

    property var  _pmc:                 planMasterController
    property var  _missionController:   _pmc.missionController
    property var  _geoFenceController:  _pmc.geoFenceController
    property var  _rallyController:     _pmc.rallyPointController
    property var  _vehicle:             _pmc.managerVehicle
    property bool _offline:             _pmc.offline
    readonly property var _planStore:   QGroundControl.corePlugin.planStore
    property bool _inStoreFile:         _planStore ? _planStore.isStoreFile(_pmc.currentPlanFile) : false
    property bool _savedInUserFile:     _pmc.currentPlanFile !== "" && !_inStoreFile
    property real _pad:                 ScreenTools.defaultFontPixelWidth
    property real _cardRadius:          ScreenTools.defaultFontPixelHeight * 0.5

    // ------------------------------------------------------------------ plan content
    // Spray patterns in the plan (SprayComplexItem exposes litersRequired)
    property var _sprayItems: {
        const items = []
        const vis = _missionController.visualItems
        if (vis) {
            for (let i = 0; i < vis.count; i++) {
                const item = vis.get(i)
                if (item && typeof item.litersRequired === "number") {
                    items.push(item)
                }
            }
        }
        return items
    }
    property int  _sprayIndex:  0
    property var  _sprayItem:   _sprayItems.length > 0 ? _sprayItems[Math.min(_sprayIndex, _sprayItems.length - 1)] : null
    /// TreeSprayComplexItem (spraying tree by tree) has treeCount
    function _isTreeItem(item) { return item !== null && item !== undefined && typeof item.treeCount === "number" }
    property bool _treeMode:    _isTreeItem(_sprayItem)

    property var _takeoffItem: {
        const vis = _missionController.visualItems
        if (vis) {
            for (let i = 0; i < vis.count; i++) {
                const item = vis.get(i)
                if (item && item.isTakeoffItem) {
                    return item
                }
            }
        }
        return null
    }

    function _sum(prop) {
        let total = 0
        for (let i = 0; i < _sprayItems.length; i++) {
            const v = _sprayItems[i][prop]
            if (typeof v === "number" && !isNaN(v)) {
                total += v
            }
        }
        return total
    }

    function _num(v, decimals) {
        return v.toLocaleString(Qt.locale(), "f", decimals)
    }

    function _time(sec) {
        const s = Math.round(sec)
        const h = Math.floor(s / 3600)
        const m = Math.floor((s % 3600) / 60)
        return h > 0 ? qsTr("%1 j %2 mnt").arg(h).arg(m) : qsTr("%1 mnt").arg(Math.max(m, s > 0 ? 1 : 0))
    }

    // ------------------------------------------------------------------ API used by PlanView
    function selectNextNotReady() {
        for (var i = 0; i < _missionController.visualItems.count; i++) {
            var vmi = _missionController.visualItems.get(i)
            if (vmi.readyForSaveState === VisualMissionItem.NotReadyForSaveData) {
                _missionController.setCurrentPlanViewSeqNum(vmi.sequenceNumber, true)
                break
            }
        }
    }

    function selectLayer(nodeType) {
        root.open = true
        const info = PlanEditLayers.infoForNodeType(nodeType)
        if (info) {
            root.editingLayerChangeRequested(info.layer)
        }
    }

    function toggle() {
        root.open = !root.open
    }

    /// After a plan was opened: its first spray area gets the drag handles on the map
    function editFirstArea() {
        _sprayIndex = 0
        Qt.callLater(function() {
            if (root._sprayItem) {
                root._editOnMap(root._sprayItem)
            }
        })
    }

    // ------------------------------------------------------------------ actions
    /// Make the spray item the current item: its field polygon gets the drag handles on the map
    function _editOnMap(item) {
        if (item) {
            _missionController.setCurrentPlanViewSeqNum(item.sequenceNumber, true)
        }
    }

    /// name: "Penyemprotan" (field, lanes) or "Semprot per pohon" (trees); the plan creators add
    /// takeoff and return to launch around it
    function _createFromTemplate(name) {
        const create = function() {
            _pmc.startUserPlan()
            const creators = _pmc.planCreators
            let done = false
            for (let i = 0; creators && i < creators.count; i++) {
                const c = creators.get(i)
                if (c && c.name === name) {          // SprayPlanCreator / TreePlanCreator
                    c.createPlan(root.editorMap.center)
                    done = true
                    break
                }
            }
            if (!done) {
                _missionController.insertComplexMissionItem(name, root.editorMap.center, -1, true)
            }
            root._sprayIndex = 0
            Qt.callLater(function() { root._editOnMap(root._sprayItem) })
        }
        if (_pmc.containsItems) {
            QGroundControl.showMessageDialog(root, qsTr("Buat rencana baru"),
                                             qsTr("Rencana di editor akan diganti dengan rencana baru. Lanjutkan?"),
                                             Dialog.Yes | Dialog.Cancel, create)
        } else {
            create()
        }
    }

    // Opening the menu with nothing selected makes the spray area editable on the map. When the
    // user picked another item on the map (which also opens the menu) that choice is kept; the
    // "Edit batas lahan di peta" button switches back.
    onOpenChanged: {
        if (open && editingLayer === PlanEditLayers.layerMission && _sprayItem && !_sprayItem.isCurrentItem
                && _missionController.currentPlanViewSeqNum <= 0) {
            _editOnMap(_sprayItem)
        }
    }

    // ------------------------------------------------------------------ slide in / out
    // (PlanView uses width + anchors.rightMargin for the free map area)
    anchors.rightMargin: open ? 0 : -width
    Behavior on anchors.rightMargin { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    visible: anchors.rightMargin > -width

    Rectangle {
        anchors.fill:   parent
        color:          IteragriTheme.pageBackground
        opacity:        0.97

        Rectangle {
            anchors.left:   parent.left
            anchors.top:    parent.top
            anchors.bottom: parent.bottom
            width:          1
            color:          IteragriTheme.border
        }
    }

    // Block clicks to the map under the menu
    DeadMouseArea {
        anchors.fill: parent
    }

    ColumnLayout {
        anchors.fill:       parent
        anchors.margins:    root._pad
        spacing:            root._pad

        // ---- header ----
        RowLayout {
            Layout.fillWidth:   true
            spacing:            root._pad

            Rectangle {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 2.4
                Layout.preferredHeight: Layout.preferredWidth
                radius:                 width * 0.3
                color:                  IteragriTheme.primary

                QGCColoredImage {
                    anchors.centerIn:   parent
                    width:              parent.width * 0.6
                    height:             width
                    source:             "/iteragri/icons/spray-menu.svg"
                    color:              "white"
                }
            }

            ColumnLayout {
                Layout.fillWidth:   true
                spacing:            0

                QGCLabel {
                    text:           qsTr("Penyemprotan")
                    font.pointSize: ScreenTools.largeFontPointSize
                    font.bold:      true
                    color:          IteragriTheme.navy
                }
                QGCLabel {
                    Layout.fillWidth:   true
                    text: {
                        if (root._savedInUserFile)  return root._pmc.currentPlanFileName
                        if (root.planMatchesDrone)  return qsTr("Rencana di Drone %1").arg(root._vehicle.id)
                        return root._pmc.containsItems ? qsTr("Rencana baru (belum disimpan)") : qsTr("Belum ada rencana")
                    }
                    elide:              Text.ElideMiddle
                    font.pointSize:     ScreenTools.smallFontPointSize
                    color:              IteragriTheme.textMuted
                }
            }

            Rectangle {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 2
                Layout.preferredHeight: Layout.preferredWidth
                radius:                 width / 2
                color:                  closeMouse.pressed ? IteragriTheme.border : IteragriTheme.card

                QGCColoredImage {
                    anchors.centerIn:   parent
                    width:              parent.width * 0.5
                    height:             width
                    source:             "/iteragri/icons/close.svg"
                    color:              IteragriTheme.navy
                }
                QGCMouseArea {
                    id:             closeMouse
                    anchors.fill:   parent
                    onClicked:      root.open = false
                }
            }
        }

        // ---- Misi / Geofence / Rally ----
        LayerSegmented {
            Layout.fillWidth:   true
            model:              PlanEditLayers.layerInfos
            editingLayer:       root.editingLayer
            onLayerChosen:      (nodeType) => root.selectLayer(nodeType)
        }

        // ---- page per layer ----
        StackLayout {
            Layout.fillWidth:   true
            Layout.fillHeight:  true
            currentIndex:       root.editingLayer === PlanEditLayers.layerFence ? 1
                                                                                : (root.editingLayer === PlanEditLayers.layerRally ? 2 : 0)

            // ================================================================ Misi
            // one scrolling page: nothing is hidden below the bottom edge on a small screen
            QGCFlickable {
                id:             missionFlick
                contentWidth:   width
                contentHeight:  missionColumn.implicitHeight
                clip:           true

                ColumnLayout {
                id:         missionColumn
                width:      missionFlick.width
                spacing:    root._pad

                // -- empty plan: the spray template --
                Rectangle {
                    Layout.fillWidth:       true
                    Layout.preferredHeight: templateColumn.implicitHeight + root._pad * 2.4
                    radius:                 root._cardRadius
                    color:                  IteragriTheme.card
                    border.width:           1
                    border.color:           IteragriTheme.border
                    visible:                root._sprayItems.length === 0

                    ColumnLayout {
                        id:                 templateColumn
                        anchors.left:       parent.left
                        anchors.right:      parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins:    root._pad * 1.2
                        spacing:            root._pad

                        QGCLabel {
                            Layout.fillWidth:   true
                            text:               qsTr("Belum ada area semprot")
                            font.bold:          true
                            color:              IteragriTheme.navy
                        }
                        QGCLabel {
                            Layout.fillWidth:   true
                            text:               qsTr("Rencana lahan: lepas landas → area semprot 0,3 ha → mendarat. Atur batas lahan di peta (geser titik sudut, atau Polygon / Track), lalu isi parameter semprot di sini.")
                            wrapMode:           Text.WordWrap
                            font.pointSize:     ScreenTools.smallFontPointSize
                            color:              IteragriTheme.textMuted
                        }
                        ShellButton {
                            Layout.fillWidth:   true
                            text:               qsTr("Buat rencana baru")
                            iconSource:         "/iteragri/icons/spray-menu.svg"
                            onClicked:          root._createFromTemplate("Penyemprotan")
                        }
                        QGCLabel {
                            Layout.fillWidth:   true
                            text:               qsTr("Rencana per pohon (sawit): tiap pohon punya titik, tinggi drone dan dosis sendiri. Tambah pohon dengan ketuk peta atau Track.")
                            wrapMode:           Text.WordWrap
                            font.pointSize:     ScreenTools.smallFontPointSize
                            color:              IteragriTheme.textMuted
                        }
                        ShellButton {
                            Layout.fillWidth:   true
                            text:               qsTr("Buat rencana per pohon")
                            iconSource:         "/iteragri/icons/spray-menu.svg"
                            variant:            "secondary"
                            onClicked:          root._createFromTemplate("Semprot per pohon")
                        }
                    }
                }

                // -- spray summary --
                Rectangle {
                    Layout.fillWidth:       true
                    Layout.preferredHeight: summaryGrid.implicitHeight + root._pad * 1.6
                    radius:                 root._cardRadius
                    color:                  IteragriTheme.card
                    border.width:           1
                    border.color:           IteragriTheme.border
                    visible:                root._sprayItems.length > 0

                    GridLayout {
                        id:                 summaryGrid
                        anchors.left:       parent.left
                        anchors.right:      parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins:    root._pad * 0.8
                        columns:            3
                        rowSpacing:         ScreenTools.defaultFontPixelHeight * 0.4
                        columnSpacing:      root._pad

                        Repeater {
                            model: root._sprayItems.length === 0 ? [] : [
                                root._treeMode
                                    ? { icon: "pattern",   label: qsTr("Pohon"),      value: root._num(root._sum("treeCount"), 0),       unit: "" }
                                    : { icon: "area",      label: qsTr("Luas lahan"), value: root._num(root._sum("fieldAreaHa"), 2),     unit: qsTr("ha") },
                                root._treeMode
                                    ? { icon: "tank",      label: qsTr("Dosis rata2"), value: root._num(root._sum("treeCount") > 0 ? root._sum("litersRequired") / root._sum("treeCount") : 0, 2), unit: qsTr("L") }
                                    : { icon: "pattern",   label: qsTr("Jalur"),      value: root._num(root._sum("laneCount"), 0),       unit: "" },
                                { icon: "tank",        label: qsTr("Cairan"),     value: root._num(root._sum("litersRequired"), 1),  unit: "L" },
                                { icon: "refill",      label: qsTr("Isi ulang"),  value: root._num(root._sum("refillsRequired"), 0), unit: qsTr("kali") },
                                { icon: "route",       label: qsTr("Jarak"),      value: root._num((root._sum("sprayLengthM") + root._sum("transitLengthM")) / 1000, 2), unit: "km" },
                                { icon: "flight-time", label: qsTr("Waktu"),      value: root._time(root._sum("totalTimeSec")),       unit: "" }
                            ]

                            RowLayout {
                                required property var modelData
                                Layout.fillWidth:   true
                                spacing:            ScreenTools.defaultFontPixelWidth * 0.6

                                Rectangle {
                                    Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.8
                                    Layout.preferredHeight: Layout.preferredWidth
                                    radius:                 width * 0.3
                                    color:                  "#e3f3fb"

                                    QGCColoredImage {
                                        anchors.centerIn:   parent
                                        width:              parent.width * 0.6
                                        height:             width
                                        source:             "/iteragri/icons/" + modelData.icon + ".svg"
                                        color:              IteragriTheme.primary
                                    }
                                }

                                ColumnLayout {
                                    spacing: 0
                                    QGCLabel {
                                        text:           modelData.label.toUpperCase()
                                        font.pointSize: ScreenTools.smallFontPointSize
                                        font.bold:      true
                                        color:          IteragriTheme.textMuted
                                    }
                                    QGCLabel {
                                        text:           modelData.value + (modelData.unit !== "" ? " " + modelData.unit : "")
                                        font.bold:      true
                                        color:          IteragriTheme.navy
                                    }
                                }
                            }
                        }
                    }
                }

                // -- more than one spray area: pick the one to edit --
                Flow {
                    Layout.fillWidth:   true
                    spacing:            ScreenTools.defaultFontPixelWidth * 0.5
                    visible:            root._sprayItems.length > 1

                    Repeater {
                        model: root._sprayItems.length

                        Rectangle {
                            required property int index
                            property bool _sel: index === Math.min(root._sprayIndex, root._sprayItems.length - 1)
                            width:          chipText.implicitWidth + ScreenTools.defaultFontPixelWidth * 2
                            height:         chipText.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.6
                            radius:         height / 2
                            color:          _sel ? IteragriTheme.primary : IteragriTheme.card
                            border.width:   1
                            border.color:   _sel ? IteragriTheme.primary : IteragriTheme.border

                            QGCLabel {
                                id:                 chipText
                                anchors.centerIn:   parent
                                text:               (root._isTreeItem(root._sprayItems[index]) ? qsTr("Pohon %1") : qsTr("Area %1")).arg(index + 1)
                                font.bold:          true
                                color:              parent._sel ? "white" : IteragriTheme.navy
                            }
                            QGCMouseArea {
                                anchors.fill:   parent
                                onClicked: {
                                    root._sprayIndex = index
                                    root._editOnMap(root._sprayItems[index])
                                }
                            }
                        }
                    }
                }

                // -- takeoff altitude + spray editor (data lahan, parameter, zona larangan) --
                        Rectangle {
                            Layout.fillWidth:       true
                            Layout.preferredHeight: takeoffRow.implicitHeight + root._pad * 1.4
                            radius:                 root._cardRadius
                            color:                  IteragriTheme.card
                            border.width:           1
                            border.color:           IteragriTheme.border
                            visible:                root._takeoffItem !== null && root._takeoffItem.altitude !== undefined

                            RowLayout {
                                id:                 takeoffRow
                                anchors.left:       parent.left
                                anchors.right:      parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.margins:    root._pad * 0.8
                                spacing:            root._pad

                                QGCColoredImage {
                                    Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.4
                                    Layout.preferredHeight: Layout.preferredWidth
                                    source:                 "/iteragri/icons/takeoff.svg"
                                    color:                  IteragriTheme.primary
                                }
                                QGCLabel {
                                    Layout.fillWidth:   true
                                    text:               qsTr("Ketinggian lepas landas")
                                    color:              IteragriTheme.navy
                                }
                                FactTextField {
                                    Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 16.5
                                    fact:                   root._takeoffItem && root._takeoffItem.altitude ? root._takeoffItem.altitude : null
                                    visible:                fact !== null
                                }
                            }
                        }

                        ShellButton {
                            Layout.fillWidth:   true
                            text:               root._treeMode ? qsTr("Edit pohon di peta") : qsTr("Edit batas lahan di peta")
                            iconSource:         "/iteragri/icons/boundary.svg"
                            variant:            "secondary"
                            visible:            root._sprayItem !== null && !root._sprayItem.isCurrentItem
                            onClicked:          root._editOnMap(root._sprayItem)
                        }

                        Loader {
                            id:                 sprayEditorLoader
                            Layout.fillWidth:   true
                            property var _item: root._sprayItem

                            on_ItemChanged: _load()
                            Component.onCompleted: _load()

                            function _load() {
                                if (_item) {
                                    setSource(_item.editorQml, { missionItem: _item, availableWidth: Qt.binding(() => sprayEditorLoader.width) })
                                } else {
                                    setSource("")
                                }
                            }
                        }
                }
            }

            // ================================================================ Geofence
            QGCFlickable {
                id:             fenceFlick
                contentWidth:   width
                contentHeight:  fenceEditor.height
                clip:           true

                GeoFenceEditor {
                    id:                     fenceEditor
                    width:                  fenceFlick.width
                    myGeoFenceController:   root._geoFenceController
                    flightMap:              root.editorMap
                }
            }

            // ================================================================ Rally
            QGCFlickable {
                id:             rallyFlick
                contentWidth:   width
                contentHeight:  rallyColumn.implicitHeight
                clip:           true

                ColumnLayout {
                    id:         rallyColumn
                    width:      rallyFlick.width
                    spacing:    ScreenTools.defaultFontPixelHeight * 0.3

                    RallyPointEditorHeader {
                        Layout.fillWidth:   true
                        controller:         root._rallyController
                    }

                    Repeater {
                        model: root._rallyController.points

                        RallyPointItemEditor {
                            required property var object
                            Layout.fillWidth:   true
                            rallyPoint:         object
                            controller:         root._rallyController
                        }
                    }
                }
            }
        }

        // ---- status of the whole plan (mission, geofence, rally); the buttons are at the top right ----
        Rectangle {
            Layout.fillWidth:       true
            Layout.preferredHeight: footerColumn.implicitHeight + root._pad * 1.6
            radius:                 root._cardRadius
            color:                  IteragriTheme.card
            border.width:           1
            border.color:           IteragriTheme.border

            ColumnLayout {
                id:                 footerColumn
                anchors.left:       parent.left
                anchors.right:      parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins:    root._pad * 0.8
                spacing:            root._pad * 0.6

                QGCLabel {
                    Layout.fillWidth:   true
                    text: {
                        if (!root._pmc.containsItems)          return qsTr("Rencana masih kosong")
                        if (!root._savedInUserFile)            return qsTr("● Belum disimpan ke file")
                        return root._pmc.dirtyForSave ? qsTr("● Ada perubahan belum disimpan") : qsTr("✓ Tersimpan di file")
                    }
                    font.pointSize:     ScreenTools.smallFontPointSize
                    // a plan restored from the drone without a file is safe on the drone: no warning colour
                    color:              root._pmc.containsItems && (root._pmc.dirtyForSave || (!root._savedInUserFile && !root.planMatchesDrone))
                                        ? IteragriTheme.amber : IteragriTheme.textMuted
                }
                QGCLabel {
                    Layout.fillWidth:   true
                    visible: root._pmc.containsItems || root._offline
                    text: {
                        if (root._offline)                return qsTr("Tidak ada drone terhubung: upload nonaktif")
                        if (root._pmc.syncInProgress)     return qsTr("Mengirim / mengambil rencana…")
                        return root.planMatchesDrone ? qsTr("✓ Sama dengan rencana di Drone %1").arg(root._vehicle.id)
                                                     : qsTr("● Belum di-upload ke Drone %1").arg(root._vehicle.id)
                    }
                    font.pointSize:     ScreenTools.smallFontPointSize
                    color:              !root._offline && !root.planMatchesDrone ? IteragriTheme.amber : IteragriTheme.textMuted
                }

            }
        }
    }
}
