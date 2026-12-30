import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.PlanView

import Iteragri.UI

/// "Cargo" menu of the Plan view (slides in from the right). Same interface towards PlanView as
/// SprayMenu; PlanView shows the one of the mission page.
///
///   Misi      AB or Waypoint: one button for a new plan, then summary, route editor
///             (CargoEditor), how several drones work together (CargoTeamCard)
///   Geofence, Rally  QGC's editors
Item {
    id: root

    required property var editorMap
    required property var planMasterController

    property int  editingLayer:     PlanEditLayers.layerMission
    property bool open:             false
    property bool planMatchesDrone: false      ///< editor = the plan on the drone

    signal editingLayerChangeRequested(int layer)

    property var  _pmc:                 planMasterController
    property var  _missionController:   _pmc.missionController
    property var  _geoFenceController:  _pmc.geoFenceController
    property var  _rallyController:     _pmc.rallyPointController
    property var  _vehicle:             _pmc.managerVehicle
    property bool _offline:             _pmc.offline
    property var  _cargo:               QGroundControl.corePlugin.cargo
    readonly property var _planStore:   QGroundControl.corePlugin.planStore
    property bool _inStoreFile:         _planStore ? _planStore.isStoreFile(_pmc.currentPlanFile) : false
    property bool _savedInUserFile:     _pmc.currentPlanFile !== "" && !_inStoreFile
    property real _pad:                 ScreenTools.defaultFontPixelWidth
    property real _cardRadius:          ScreenTools.defaultFontPixelHeight * 0.5

    // ------------------------------------------------------------------ plan content
    /// CargoComplexItem of the plan (it has deliveryCount)
    readonly property var cargoItem: _find(item => typeof item.deliveryCount === "number")
    property var _takeoffItem:       _find(item => item.isTakeoffItem)
    property int _otherItems:        _missionController.visualItems ? _missionController.visualItems.count - 1 : 0

    function _find(test) {
        const vis = _missionController.visualItems
        if (vis) {
            for (let i = 0; i < vis.count; i++) {
                const item = vis.get(i)
                if (item && test(item)) {
                    return item
                }
            }
        }
        return null
    }
    function _num(v, decimals) {
        return v.toLocaleString(Qt.locale("id_ID"), "f", decimals)
    }

    // The mode of the page and of the plan stay the same; the plan wins when one is opened
    onCargoItemChanged: {
        if (cargoItem) {
            if (_creating) {
                cargoItem.team = _cargo.fleet.mode
            } else {
                if (_cargo.mode !== 0) {
                    _cargo.mode = cargoItem.routeMode
                }
                _cargo.fleet.mode = cargoItem.team
            }
        }
    }
    property bool _creating: false

    Connections {
        target: root._cargo
        function onModeChanged() {
            if (root.cargoItem && root._cargo.mode !== 0) {
                root.cargoItem.routeMode = root._cargo.mode
            }
        }
    }
    // take off to route height
    Connections {
        target: root.cargoItem ? root.cargoItem.routeAlt : null
        function onRawValueChanged(value) {
            if (root._takeoffItem && root._takeoffItem.altitude && root.cargoItem) {
                root._takeoffItem.altitude.rawValue = root.cargoItem.routeAlt.rawValue
            }
        }
    }

    // ------------------------------------------------------------------ API used by PlanView
    function selectNextNotReady() {
        _edit()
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
    /// After a plan was opened
    function editFirstArea() {
        Qt.callLater(_edit)
    }
    /// Cargo item = current item: its markers can be dragged and the map toolbar is shown
    function _edit() {
        if (cargoItem) {
            _missionController.setCurrentPlanViewSeqNum(cargoItem.sequenceNumber, true)
        }
    }

    function _create() {
        const create = function() {
            root._creating = true
            if (root._cargo.mode === 0) {
                root._cargo.mode = 1
            }
            _pmc.startUserPlan()
            const creators = _pmc.planCreators
            let done = false
            for (let i = 0; creators && i < creators.count; i++) {
                const c = creators.get(i)
                if (c && c.name === "Antar barang") {      // CargoPlanCreator
                    c.createPlan(root.editorMap.center)
                    done = true
                    break
                }
            }
            root._creating = false
            if (!done || !root.cargoItem) {
                QGroundControl.showMessageDialog(root, qsTr("Rencana cargo tidak bisa dibuat"),
                                                 qsTr("Rencana cargo hanya untuk multirotor dan VTOL. Periksa jenis drone yang terhubung (FRAME_CLASS)."))
            }
        }
        if (_pmc.containsItems) {
            QGroundControl.showMessageDialog(root, qsTr("Buat rencana baru"),
                                             qsTr("Rencana di editor akan diganti dengan rencana baru. Lanjutkan?"),
                                             Dialog.Yes | Dialog.Cancel, create)
        } else {
            create()
        }
    }

    onOpenChanged: {
        if (open && editingLayer === PlanEditLayers.layerMission && cargoItem && !cargoItem.isCurrentItem
                && _missionController.currentPlanViewSeqNum <= 0) {
            _edit()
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
                    source:             "/iteragri/icons/cargo.svg"
                    color:              "white"
                }
            }

            ColumnLayout {
                Layout.fillWidth:   true
                spacing:            0

                QGCLabel {
                    text:           root._cargo.mode === 2 ? qsTr("Cargo · Waypoint") : qsTr("Cargo · AB")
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
            QGCFlickable {
                id:             missionFlick
                contentWidth:   width
                contentHeight:  missionColumn.implicitHeight
                clip:           true

                ColumnLayout {
                    id:         missionColumn
                    width:      missionFlick.width
                    spacing:    root._pad

                    CargoChoice {
                        Layout.fillWidth:   true
                        model: [ { value: 1, text: qsTr("AB: satu tujuan") }, { value: 2, text: qsTr("Waypoint: banyak titik") } ]
                        current:            root._cargo.mode
                        onPicked:           (value) => root._cargo.mode = value
                    }

                    // -- no cargo plan --
                    Rectangle {
                        Layout.fillWidth:       true
                        Layout.preferredHeight: templateColumn.implicitHeight + root._pad * 2.4
                        radius:                 root._cardRadius
                        color:                  IteragriTheme.card
                        border.width:           1
                        border.color:           IteragriTheme.border
                        visible:                root.cargoItem === null

                        ColumnLayout {
                            id:                 templateColumn
                            anchors.left:       parent.left
                            anchors.right:      parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins:    root._pad * 1.2
                            spacing:            root._pad

                            QGCLabel {
                                Layout.fillWidth:   true
                                text:               root._otherItems > 0 ? qsTr("Rencana ini bukan rencana cargo") : qsTr("Belum ada rencana cargo")
                                font.bold:          true
                                color:              IteragriTheme.navy
                            }
                            QGCLabel {
                                Layout.fillWidth:   true
                                text: root._otherItems > 0
                                      ? qsTr("Isinya %1 item misi yang dibaca dari drone atau dari misi lain (misalnya drone pengikut formasi). Buat rencana baru untuk menggantinya.").arg(root._otherItems)
                                      : (root._cargo.mode === 2
                                         ? qsTr("Lepas landas dari A, lewati titik-titik, antar di titik yang dipilih, lalu pulang atau selesai.")
                                         : qsTr("Lepas landas dari A, antar ke B, lalu pulang atau selesai di B."))
                                wrapMode:           Text.WordWrap
                                font.pointSize:     ScreenTools.smallFontPointSize
                                color:              IteragriTheme.textMuted
                            }
                            ShellButton {
                                Layout.fillWidth:   true
                                text:               root._cargo.mode === 2 ? qsTr("Buat rencana waypoint") : qsTr("Buat rencana AB")
                                iconSource:         "/iteragri/icons/plus.svg"
                                onClicked:          root._create()
                            }
                        }
                    }

                    // -- summary --
                    Rectangle {
                        Layout.fillWidth:       true
                        Layout.preferredHeight: summaryRow.implicitHeight + root._pad * 1.6
                        radius:                 root._cardRadius
                        color:                  IteragriTheme.card
                        border.width:           1
                        border.color:           IteragriTheme.border
                        visible:                root.cargoItem !== null && root.cargoItem.pointCount > 0

                        RowLayout {
                            id:                 summaryRow
                            anchors.left:       parent.left
                            anchors.right:      parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins:    root._pad

                            Repeater {
                                model: root.cargoItem === null ? [] : [
                                    { label: qsTr("Titik antar"), value: String(root.cargoItem.deliveryCount) },
                                    { label: qsTr("Jarak"),       value: root.cargoItem.routeLengthM < 1000 ? qsTr("%1 m").arg(root._num(root.cargoItem.routeLengthM, 0))
                                                                                                            : qsTr("%1 km").arg(root._num(root.cargoItem.routeLengthM / 1000, 2)) },
                                    { label: qsTr("Waktu"),       value: qsTr("± %1 mnt").arg(root._num(root.cargoItem.totalTimeSec / 60, 1)) }
                                ]

                                ColumnLayout {
                                    required property var modelData
                                    Layout.fillWidth:   true
                                    spacing:            0
                                    QGCLabel { text: modelData.label; font.pointSize: ScreenTools.smallFontPointSize; color: IteragriTheme.textMuted }
                                    QGCLabel { text: modelData.value; font.bold: true; color: IteragriTheme.navy }
                                }
                            }
                        }
                    }

                    ShellButton {
                        Layout.fillWidth:   true
                        text:               qsTr("Edit rute di peta")
                        iconSource:         "/iteragri/icons/route.svg"
                        variant:            "secondary"
                        visible:            root.cargoItem !== null && !root.cargoItem.isCurrentItem
                        onClicked:          root._edit()
                    }

                    Loader {
                        id:                 editorLoader
                        Layout.fillWidth:   true
                        property var _item: root.cargoItem

                        on_ItemChanged: _load()
                        Component.onCompleted: _load()

                        function _load() {
                            if (_item) {
                                setSource(_item.editorQml, { missionItem: _item, availableWidth: Qt.binding(() => editorLoader.width) })
                            } else {
                                setSource("")
                            }
                        }
                    }

                    CargoTeamCard {
                        Layout.fillWidth:       true
                        planMasterController:   root._pmc
                        cargoItem:              root.cargoItem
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
