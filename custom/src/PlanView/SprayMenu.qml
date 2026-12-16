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
///   Misi      "Edit rencana": the plan on the drone (copy of the last upload, with the spray area)
///             and the saved plan files, each opened for editing with one tap;
///             spray template only: an empty plan gets one "Buat dari template penyemprotan"
///             button (takeoff, spray area, land); then the spray editor (data lahan, parameter
///             semprot, zona larangan), the spray summary and the takeoff altitude. QGC's plan
///             info, defaults, mission item list and transform panels are not shown.
///   Geofence  only QGC's geofence editor.
///   Rally     only QGC's rally point editor.
///   bottom    Simpan / Upload ke drone (+ Buka, Simpan sebagai, Kosongkan) for the whole plan, with its status.
Item {
    id: root

    required property var editorMap
    required property var planMasterController

    property int  editingLayer:  PlanEditLayers.layerMission
    property bool open:          false
    /// Editor = the plan on the drone (PlanView.planMatchesDrone)
    property bool planMatchesDrone: false

    signal editingLayerChangeRequested(int layer)
    /// Open a plan file for editing / put the plan on the drone back in the editor (PlanView)
    signal editPlanFileRequested(string file)
    signal editPlanOnDroneRequested()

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
    function editFirstSprayArea() {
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

    function _createFromTemplate() {
        const create = function() {
            const creators = _pmc.planCreators
            let done = false
            for (let i = 0; creators && i < creators.count; i++) {
                const c = creators.get(i)
                if (c && c.name === "Penyemprotan") {          // SprayPlanCreator: takeoff, spray, land
                    c.createPlan(root.editorMap.center)
                    done = true
                    break
                }
            }
            if (!done) {
                _missionController.insertComplexMissionItem("Penyemprotan", root.editorMap.center, -1, true)
            }
            root._sprayIndex = 0
            Qt.callLater(function() { root._editOnMap(root._sprayItem) })
        }
        if (_pmc.containsItems) {
            QGroundControl.showMessageDialog(root, qsTr("Template penyemprotan"),
                                             qsTr("Rencana di editor akan diganti dengan template penyemprotan. Lanjutkan?"),
                                             Dialog.Yes | Dialog.Cancel, create)
        } else {
            create()
        }
    }

    function _save() {
        // a copy kept by PlanStore (plan restored from a drone) is not the user's file
        if (!_savedInUserFile) {
            _pmc.saveToSelectedFile()
        } else {
            _pmc.saveToCurrent()
        }
    }

    /// Runs action, after a question when the editor holds changes that would be lost
    function _replaceEditor(action) {
        const planSafeOnDisk = !_pmc.dirtyForSave && _savedInUserFile
        const unsent = _pmc.dirtyForUpload && !_offline && !planSafeOnDisk && !planMatchesDrone
        if (_pmc.containsItems && (_pmc.dirtyForSave || unsent)) {
            QGroundControl.showMessageDialog(root, qsTr("Buka rencana"),
                                             qsTr("Perubahan yang belum disimpan / belum di-upload akan hilang. Lanjutkan?"),
                                             Dialog.Yes | Dialog.Cancel, action)
        } else {
            action()
        }
    }

    function _open() {
        _replaceEditor(function() { root._pmc.loadFromSelectedFile() })
    }

    function _editFile(file) {
        _replaceEditor(function() { root.editPlanFileRequested(file) })
    }

    function _editOnDrone() {
        _replaceEditor(function() { root.editPlanOnDroneRequested() })
    }

    // ------------------------------------------------------------------ Edit rencana
    property bool   _plansExpanded: false
    property var    _savedPlans:    []
    property string _dronePlanFile: ""      ///< editable copy of the plan the drone holds, "" if none

    function _refreshPlans() {
        _savedPlans = _planStore ? _planStore.savedPlans() : []
        _dronePlanFile = (_planStore && !_offline) ? _planStore.uploadedPlanFile(_vehicle) : ""
    }

    function _sameFile(a, b) {
        return a !== "" && b !== "" && a.replace(/\\/g, "/").toLowerCase() === b.replace(/\\/g, "/").toLowerCase()
    }

    // the list is read again whenever it may have changed
    Connections {
        target: root._pmc
        function onCurrentPlanFileChanged()  { root._refreshPlans() }
        function onManagerVehicleChanged()   { Qt.callLater(root._refreshPlans) }
        function onSyncInProgressChanged()   { if (!root._pmc.syncInProgress) Qt.callLater(root._refreshPlans) }
        function onContainsItemsChanged()    { root._refreshPlans() }
    }
    Connections {
        target: root._planStore
        function onUploadRemembered(vehicleId) { root._refreshPlans() }
    }
    Component.onCompleted: Qt.callLater(_refreshPlans)

    function _clear() {
        QGroundControl.showMessageDialog(root, qsTr("Kosongkan editor"),
                                         qsTr("Hapus semua isi rencana dari editor? Rencana yang sudah ada di drone tidak ikut terhapus."),
                                         Dialog.Yes | Dialog.Cancel, function() { root._pmc.removeAll() })
    }

    // Opening the menu with nothing selected makes the spray area editable on the map. When the
    // user picked another item on the map (which also opens the menu) that choice is kept; the
    // "Edit batas lahan di peta" button switches back.
    onOpenChanged: {
        if (open) {
            _refreshPlans()
        }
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
            ColumnLayout {
                spacing: root._pad

                // -- Edit rencana: the plan on the drone and the saved plan files --
                Rectangle {
                    id:                     editPlansCard
                    Layout.fillWidth:       true
                    Layout.preferredHeight: editPlansColumn.implicitHeight + root._pad * 1.6
                    radius:                 root._cardRadius
                    color:                  IteragriTheme.card
                    border.width:           1
                    border.color:           IteragriTheme.border

                    // open while there is no spray area to edit; otherwise on request
                    property bool _expanded:  root._plansExpanded || root._sprayItems.length === 0
                    property real _rowHeight: ScreenTools.defaultFontPixelHeight * 2.6

                    ColumnLayout {
                        id:                 editPlansColumn
                        anchors.left:       parent.left
                        anchors.right:      parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins:    root._pad * 0.8
                        spacing:            root._pad * 0.6

                        RowLayout {
                            Layout.fillWidth:   true
                            spacing:            root._pad * 0.6

                            QGCColoredImage {
                                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.2
                                Layout.preferredHeight: Layout.preferredWidth
                                source:                 "/iteragri/icons/edit.svg"
                                color:                  IteragriTheme.primary
                            }
                            QGCLabel {
                                Layout.fillWidth:   true
                                text:               qsTr("Edit rencana")
                                font.bold:          true
                                color:              IteragriTheme.navy
                            }
                            QGCLabel {
                                text:               editPlansCard._expanded ? qsTr("Tutup") : qsTr("Pilih rencana…")
                                font.pointSize:     ScreenTools.smallFontPointSize
                                font.bold:          true
                                color:              IteragriTheme.primary
                                visible:            root._sprayItems.length > 0
                            }
                            QGCColoredImage {
                                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 0.9
                                Layout.preferredHeight: Layout.preferredWidth
                                source:                 "/iteragri/icons/chev-down.svg"
                                color:                  IteragriTheme.primary
                                rotation:               editPlansCard._expanded ? 180 : 0
                                visible:                root._sprayItems.length > 0
                            }
                        }

                        // the plan the drone holds, as uploaded (with its spray area)
                        ShellButton {
                            Layout.fillWidth:   true
                            text:               qsTr("Edit rencana di Drone %1").arg(root._vehicle.id)
                            iconSource:         "/iteragri/icons/drone.svg"
                            variant:            "primary"
                            visible:            editPlansCard._expanded && !root._offline && root._dronePlanFile !== "" && !root.planMatchesDrone
                            enabled:            !root._pmc.syncInProgress
                            onClicked:          root._editOnDrone()
                        }
                        QGCLabel {
                            Layout.fillWidth:   true
                            text:               qsTr("Rencana di Drone %1 sedang dibuka di editor.").arg(root._vehicle.id)
                            wrapMode:           Text.WordWrap
                            font.pointSize:     ScreenTools.smallFontPointSize
                            color:              IteragriTheme.textMuted
                            visible:            editPlansCard._expanded && !root._offline && root._dronePlanFile !== "" && root.planMatchesDrone
                        }
                        // waypoints read from a drone without a stored upload (other GCS, older Iteragri)
                        QGCLabel {
                            Layout.fillWidth:   true
                            text:               qsTr("Rencana di Drone %1 hanya berisi titik-titik (di-upload dari GCS lain atau sebelum fitur ini), jadi area semprotnya tidak bisa diedit. Buka file rencananya di bawah, atau buat dari template.").arg(root._vehicle.id)
                            wrapMode:           Text.WordWrap
                            font.pointSize:     ScreenTools.smallFontPointSize
                            color:              IteragriTheme.amber
                            visible:            editPlansCard._expanded && !root._offline && root._dronePlanFile === ""
                                                && root._sprayItems.length === 0 && root._pmc.containsItems
                        }

                        QGCLabel {
                            Layout.fillWidth:   true
                            text:               root._savedPlans.length > 0 ? qsTr("Rencana tersimpan") : qsTr("Belum ada file rencana tersimpan")
                            font.pointSize:     ScreenTools.smallFontPointSize
                            font.bold:          true
                            color:              IteragriTheme.textMuted
                            visible:            editPlansCard._expanded
                        }

                        ListView {
                            id:                     savedPlansList
                            Layout.fillWidth:       true
                            Layout.preferredHeight: Math.min(count, 4) * editPlansCard._rowHeight
                            visible:                editPlansCard._expanded && count > 0
                            clip:                   true
                            boundsBehavior:         Flickable.StopAtBounds
                            model:                  root._savedPlans

                            delegate: Item {
                                id:     planRow
                                required property var modelData
                                property bool _current: root._sameFile(modelData.path, root._pmc.currentPlanFile)
                                width:  savedPlansList.width
                                height: editPlansCard._rowHeight

                                Rectangle {
                                    anchors.left:   parent.left
                                    anchors.right:  parent.right
                                    anchors.bottom: parent.bottom
                                    height:         1
                                    color:          IteragriTheme.border
                                }

                                RowLayout {
                                    anchors.fill:   parent
                                    spacing:        root._pad * 0.6

                                    ColumnLayout {
                                        Layout.fillWidth:   true
                                        spacing:            0
                                        QGCLabel {
                                            Layout.fillWidth:   true
                                            text:               modelData.name
                                            elide:              Text.ElideRight
                                            font.bold:          true
                                            color:              IteragriTheme.navy
                                        }
                                        QGCLabel {
                                            Layout.fillWidth:   true
                                            text:               planRow._current ? qsTr("%1 · sedang dibuka").arg(modelData.modified) : modelData.modified
                                            font.pointSize:     ScreenTools.smallFontPointSize
                                            color:              planRow._current ? IteragriTheme.primary : IteragriTheme.textMuted
                                        }
                                    }
                                    ShellButton {
                                        text:       qsTr("Edit")
                                        iconSource: "/iteragri/icons/edit.svg"
                                        variant:    "secondary"
                                        enabled:    !root._pmc.syncInProgress
                                        onClicked:  root._editFile(modelData.path)
                                    }
                                }
                            }
                        }
                    }

                    QGCMouseArea {
                        // header row toggles the list while a spray area is open in the editor
                        anchors.left:   parent.left
                        anchors.right:  parent.right
                        anchors.top:    parent.top
                        height:         root._pad * 0.8 + ScreenTools.defaultFontPixelHeight * 1.4
                        enabled:        root._sprayItems.length > 0
                        onClicked: {
                            root._plansExpanded = !editPlansCard._expanded
                            if (root._plansExpanded) {
                                root._refreshPlans()
                            }
                        }
                    }
                }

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
                            text:               qsTr("Template penyemprotan membuat: lepas landas → area semprot → mendarat. Setelah itu geser titik sudut batas lahan di peta, lalu isi parameter semprot di sini.")
                            wrapMode:           Text.WordWrap
                            font.pointSize:     ScreenTools.smallFontPointSize
                            color:              IteragriTheme.textMuted
                        }
                        ShellButton {
                            Layout.fillWidth:   true
                            text:               qsTr("Buat dari template penyemprotan")
                            iconSource:         "/iteragri/icons/spray-menu.svg"
                            onClicked:          root._createFromTemplate()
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
                                { icon: "area",        label: qsTr("Luas lahan"), value: root._num(root._sum("fieldAreaHa"), 2),     unit: qsTr("ha") },
                                { icon: "pattern",     label: qsTr("Jalur"),      value: root._num(root._sum("laneCount"), 0),       unit: "" },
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
                                text:               qsTr("Area %1").arg(index + 1)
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
                QGCFlickable {
                    id:                     missionFlick
                    Layout.fillWidth:       true
                    Layout.fillHeight:      true
                    contentWidth:           width
                    contentHeight:          missionEditColumn.implicitHeight
                    clip:                   true
                    visible:                root._sprayItems.length > 0

                    ColumnLayout {
                        id:         missionEditColumn
                        width:      missionFlick.width
                        spacing:    root._pad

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
                                    Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 11
                                    fact:                   root._takeoffItem && root._takeoffItem.altitude ? root._takeoffItem.altitude : null
                                    visible:                fact !== null
                                }
                            }
                        }

                        ShellButton {
                            Layout.fillWidth:   true
                            text:               qsTr("Edit batas lahan di peta")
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

                Item {
                    Layout.fillHeight:  true
                    visible:            root._sprayItems.length === 0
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

        // ---- save / upload (whole plan: mission, geofence, rally) ----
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

                RowLayout {
                    Layout.fillWidth:   true
                    spacing:            root._pad * 0.6

                    ShellButton {
                        Layout.fillWidth:   true
                        text:               qsTr("Simpan")
                        iconSource:         "/iteragri/icons/save.svg"
                        variant:            root._pmc.dirtyForSave || (!root._savedInUserFile && !root.planMatchesDrone) ? "primary" : "secondary"
                        enabled:            !root._pmc.syncInProgress && root._pmc.containsItems
                        onClicked:          root._save()
                    }
                    ShellButton {
                        Layout.fillWidth:   true
                        text:               root._offline ? qsTr("Upload") : qsTr("Upload ke Drone %1").arg(root._vehicle.id)
                        iconSource:         "/iteragri/icons/upload.svg"
                        variant:            root.planMatchesDrone ? "secondary" : "success"
                        enabled:            !root._pmc.syncInProgress && root._pmc.containsItems && !root._offline
                        onClicked:          root._pmc.upload()
                    }
                }

                RowLayout {
                    Layout.fillWidth:   true
                    spacing:            root._pad

                    ShellButton {
                        text:       qsTr("Buka file…")
                        variant:    "ghost"
                        enabled:    !root._pmc.syncInProgress
                        onClicked:  root._open()
                    }
                    ShellButton {
                        text:       qsTr("Simpan sebagai…")
                        variant:    "ghost"
                        enabled:    !root._pmc.syncInProgress && root._pmc.containsItems
                        onClicked:  root._pmc.saveToSelectedFile()
                    }
                    Item { Layout.fillWidth: true }
                    ShellButton {
                        text:       qsTr("Kosongkan")
                        variant:    "ghost"
                        enabled:    !root._pmc.syncInProgress && root._pmc.containsItems
                        onClicked:  root._clear()
                    }
                }
            }
        }
    }
}
