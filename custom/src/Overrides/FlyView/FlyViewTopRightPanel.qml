import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// ITERAGRI: replaces QGC's multi-vehicle panel (top right of the Fly view, shown with 2+ drones).
///
/// Stock: a list with Select All plus Arm / Disarm / Start / Pause, where Start only works for
/// drones that are already armed (it never takes off from the ground), and a second swipe page
/// for camera control. Here:
///   - collapsed by default to one header line; tap it to open,
///   - drones listed with their colour (same as the map icon and plan), mode, armed / flying,
///     battery; tick to select, tap the name to make it the active drone,
///   - actions for the selected drones: Mulai misi (arm in Guided, take off and run the uploaded
///     plan: QGC Vehicle.startMission, same as the single-drone Start), Jeda, Pulang (RTL), Arm,
///     Disarm; every action asks for confirmation naming the drones it goes to.
/// Size properties (maximumHeight, width, height) are those FlyViewWidgetLayer expects.
Rectangle {
    id:             topRightPanel
    width:          expanded ? _expandedWidth : headerRow.implicitWidth + _pad * 2
    height:         expanded ? Math.min(maximumHeight, content.implicitHeight + _pad * 2) : headerRow.implicitHeight + _pad * 1.4
    radius:         ScreenTools.defaultFontPixelHeight / 2
    color:          Qt.rgba(1, 1, 1, 0.95)
    border.color:   IteragriTheme.border
    border.width:   1
    visible:        !QGroundControl.videoManager.fullScreen && _multipleVehicles && _settingEnableMVPanel && !_lifting
    clip:           true

    property real maximumHeight
    property bool expanded: false

    property bool _settingEnableMVPanel:    QGroundControl.settingsManager.appSettings.enableMultiVehiclePanel.value
    property var  _mvm:                     QGroundControl.multiVehicleManager
    /// several drones carry one load: Jeda / Pulang for one of them would pull the others along (CargoLiftBar)
    property bool _lifting:                 !!QGroundControl.corePlugin.cargo && QGroundControl.corePlugin.cargo.lift.flying
    property bool _multipleVehicles:        _mvm.vehicles.count > 1
    property var  _selected:                _mvm.selectedVehicles
    property real _pad:                     ScreenTools.defaultFontPixelWidth
    property real _expandedWidth:           ScreenTools.defaultFontPixelWidth * 40

    // pending action waiting for confirmation: "" | "start" | "pause" | "rtl" | "arm" | "disarm"
    property string _pending: ""

    // ------------------------------------------------------------------ selection helpers
    function _selectedList() {
        const list = []
        for (let i = 0; i < _selected.count; i++) {
            list.push(_selected.get(i))
        }
        return list.sort((a, b) => a.id - b.id)
    }

    function _isSelected(vehicleId) {
        _selected.count     // dependency
        for (let i = 0; i < _selected.count; i++) {
            if (_selected.get(i).id === vehicleId) {
                return true
            }
        }
        return false
    }

    function _toggle(vehicleId) {
        if (_isSelected(vehicleId)) {
            _mvm.deselectVehicle(vehicleId)
        } else {
            _mvm.selectVehicle(vehicleId)
        }
    }

    function _selectAll() {
        for (let i = 0; i < _mvm.vehicles.count; i++) {
            const id = _mvm.vehicles.get(i).id
            if (!_isSelected(id)) {
                _mvm.selectVehicle(id)
            }
        }
    }

    // ------------------------------------------------------------------ actions
    function _applies(action, v) {
        switch (action) {
        case "start":   return !(v.flying && v.flightMode === v.missionFlightMode)
        case "pause":   return v.armed && v.flying
        case "rtl":     return v.armed
        case "arm":     return !v.armed
        case "disarm":  return v.armed && !v.flying
        }
        return false
    }

    function _targets(action) {
        _selected.count     // dependency
        return _selectedList().filter(v => _applies(action, v))
    }

    function _actionName(action) {
        switch (action) {
        case "start":   return qsTr("Mulai misi")
        case "pause":   return qsTr("Jeda")
        case "rtl":     return qsTr("Pulang (RTL)")
        case "arm":     return qsTr("Arm")
        case "disarm":  return qsTr("Disarm")
        }
        return ""
    }

    function _actionEffect(action) {
        switch (action) {
        case "start":   return qsTr("Drone di darat: arm (mode Guided), lepas landas, lalu menjalankan rencana yang sudah di-upload. Drone yang sudah terbang: pindah ke AUTO.")
        case "pause":   return qsTr("Drone berhenti dan diam di tempat.")
        case "rtl":     return qsTr("Drone pulang ke titik home dan mendarat.")
        case "arm":     return qsTr("Motor menyala. Pastikan area sekitar drone aman.")
        case "disarm":  return qsTr("Motor dimatikan (hanya drone yang di darat).")
        }
        return ""
    }

    function _run(action) {
        const targets = _targets(action)
        for (const v of targets) {
            switch (action) {
            case "start":   v.startMission(); break
            case "pause":   v.pauseVehicle(); break
            case "rtl":     v.guidedModeRTL(false); break
            case "arm":     v.armed = true; break
            case "disarm":  v.armed = false; break
            }
        }
        _pending = ""
    }

    onExpandedChanged: if (!expanded) _pending = ""

    // Block clicks to the map under the panel
    DeadMouseArea {
        anchors.fill: parent
    }

    ColumnLayout {
        id:                 content
        anchors.left:       parent.left
        anchors.right:      parent.right
        anchors.top:        parent.top
        anchors.margins:    topRightPanel._pad
        spacing:            topRightPanel._pad * 0.8

        // ---------------------------------------------------------------- header (always)
        RowLayout {
            id:                 headerRow
            Layout.fillWidth:   true
            spacing:            topRightPanel._pad * 0.6

            QGCColoredImage {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.2
                Layout.preferredHeight: Layout.preferredWidth
                source:                 "/iteragri/icons/drone.svg"
                color:                  IteragriTheme.primary
            }
            QGCLabel {
                text:       qsTr("Kontrol multi-drone")
                font.bold:  true
                color:      IteragriTheme.navy
            }
            QGCLabel {
                Layout.fillWidth:   topRightPanel.expanded
                text:               topRightPanel._selected.count > 0 ? qsTr("%1 dipilih").arg(topRightPanel._selected.count)
                                                                      : qsTr("%1 drone").arg(topRightPanel._mvm.vehicles.count)
                font.pointSize:     ScreenTools.smallFontPointSize
                color:              IteragriTheme.textMuted
            }
            QGCColoredImage {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight
                Layout.preferredHeight: Layout.preferredWidth
                source:                 "/iteragri/icons/chev-down.svg"
                color:                  IteragriTheme.navy
                rotation:               topRightPanel.expanded ? 180 : 0
            }
        }

        // ---------------------------------------------------------------- expanded content
        QGCLabel {
            Layout.fillWidth:   true
            visible:            topRightPanel.expanded
            text:               qsTr("Centang drone, lalu pilih aksi. Ketuk nama drone untuk menjadikannya drone aktif.")
            wrapMode:           Text.WordWrap
            font.pointSize:     ScreenTools.smallFontPointSize
            color:              IteragriTheme.textMuted
        }

        RowLayout {
            Layout.fillWidth:   true
            visible:            topRightPanel.expanded
            spacing:            topRightPanel._pad

            ShellButton {
                text:       qsTr("Pilih semua")
                variant:    "ghost"
                enabled:    topRightPanel._selected.count < topRightPanel._mvm.vehicles.count
                onClicked:  topRightPanel._selectAll()
            }
            ShellButton {
                text:       qsTr("Kosongkan")
                variant:    "ghost"
                enabled:    topRightPanel._selected.count > 0
                onClicked:  topRightPanel._mvm.deselectAllVehicles()
            }
        }

        // drones
        Repeater {
            model: topRightPanel.expanded ? topRightPanel._mvm.vehicles : 0

            Rectangle {
                id:                     droneRow
                required property var   object
                property var            _v:         object
                property bool           _sel:       topRightPanel._isSelected(_v.id)
                property bool           _active:    _v === topRightPanel._mvm.activeVehicle
                property var            _batt:      _v.batteries.count > 0 ? _v.batteries.get(0) : null

                Layout.fillWidth:       true
                Layout.preferredHeight: rowLayout.implicitHeight + topRightPanel._pad
                radius:                 ScreenTools.defaultBorderRadius
                color:                  _sel ? "#e3f3fb" : IteragriTheme.card
                border.width:           _active ? 2 : 1
                border.color:           _active ? DroneUtil.colorFor(_v.id) : IteragriTheme.border

                RowLayout {
                    id:                 rowLayout
                    anchors.left:       parent.left
                    anchors.right:      parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins:    topRightPanel._pad * 0.5
                    spacing:            topRightPanel._pad * 0.6

                    // tick box
                    Rectangle {
                        Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.3
                        Layout.preferredHeight: Layout.preferredWidth
                        radius:                 ScreenTools.defaultBorderRadius
                        color:                  droneRow._sel ? IteragriTheme.primary : "white"
                        border.color:           droneRow._sel ? IteragriTheme.primary : IteragriTheme.grey
                        border.width:           1.5

                        QGCLabel {
                            anchors.centerIn:   parent
                            text:               "✓"
                            font.bold:          true
                            color:              "white"
                            visible:            droneRow._sel
                        }
                        QGCMouseArea {
                            anchors.fill:       parent
                            anchors.margins:    -ScreenTools.defaultFontPixelHeight * 0.3
                            onClicked:          topRightPanel._toggle(droneRow._v.id)
                        }
                    }

                    // colour badge with the number
                    Rectangle {
                        Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.5
                        Layout.preferredHeight: Layout.preferredWidth
                        radius:                 width / 2
                        color:                  DroneUtil.colorFor(droneRow._v.id)

                        QGCLabel {
                            anchors.centerIn:   parent
                            text:               droneRow._v.id
                            font.bold:          true
                            color:              DroneUtil.textColorFor(droneRow._v.id)
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth:   true
                        spacing:            0

                        QGCLabel {
                            text:       qsTr("Drone %1").arg(droneRow._v.id) + (droneRow._active ? qsTr(" · aktif") : "")
                            font.bold:  true
                            color:      IteragriTheme.navy
                        }
                        QGCLabel {
                            text:           droneRow._v.flightMode + " · " + (droneRow._v.armed ? (droneRow._v.flying ? qsTr("terbang") : qsTr("armed")) : qsTr("di darat"))
                                            + (droneRow._batt ? " · " + droneRow._batt.percentRemaining.valueString + "%" : "")
                            font.pointSize: ScreenTools.smallFontPointSize
                            color:          IteragriTheme.textMuted
                        }
                    }
                }

                // tap anywhere except the tick box: make it the active drone
                QGCMouseArea {
                    anchors.fill:       parent
                    anchors.leftMargin: ScreenTools.defaultFontPixelHeight * 2
                    onClicked:          DroneUtil.activate(droneRow._v)
                }
            }
        }

        // actions
        GridLayout {
            Layout.fillWidth:   true
            visible:            topRightPanel.expanded && topRightPanel._pending === ""
            columns:            3
            rowSpacing:         topRightPanel._pad * 0.5
            columnSpacing:      topRightPanel._pad * 0.5

            Repeater {
                model: [
                    { id: "start",  icon: "/iteragri/icons/play.svg",    variant: "success" },
                    { id: "pause",  icon: "/iteragri/icons/pause.svg",   variant: "secondary" },
                    { id: "rtl",    icon: "/iteragri/icons/home.svg",    variant: "secondary" },
                    { id: "arm",    icon: "/iteragri/icons/power.svg",   variant: "secondary" },
                    { id: "disarm", icon: "/iteragri/icons/stop.svg",    variant: "secondary" }
                ]

                ShellButton {
                    required property var modelData
                    Layout.fillWidth:   true
                    Layout.columnSpan:  modelData.id === "start" ? 3 : 1
                    text:               topRightPanel._actionName(modelData.id)
                    iconSource:         modelData.icon
                    variant:            modelData.variant
                    enabled:            topRightPanel._targets(modelData.id).length > 0
                    onClicked:          topRightPanel._pending = modelData.id
                }
            }
        }

        QGCLabel {
            Layout.fillWidth:   true
            visible:            topRightPanel.expanded && topRightPanel._pending === "" && topRightPanel._selected.count === 0
            text:               qsTr("Belum ada drone dicentang.")
            font.pointSize:     ScreenTools.smallFontPointSize
            color:              IteragriTheme.textMuted
        }

        // confirmation
        Rectangle {
            Layout.fillWidth:       true
            Layout.preferredHeight: confirmColumn.implicitHeight + topRightPanel._pad * 1.4
            visible:                topRightPanel.expanded && topRightPanel._pending !== ""
            radius:                 ScreenTools.defaultBorderRadius
            color:                  "#fff6e0"
            border.color:           IteragriTheme.amber
            border.width:           1

            ColumnLayout {
                id:                 confirmColumn
                anchors.left:       parent.left
                anchors.right:      parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins:    topRightPanel._pad * 0.7
                spacing:            topRightPanel._pad * 0.5

                QGCLabel {
                    Layout.fillWidth:   true
                    text: {
                        const ids = topRightPanel._targets(topRightPanel._pending).map(v => v.id).join(", ")
                        return qsTr("%1 untuk Drone %2?").arg(topRightPanel._actionName(topRightPanel._pending)).arg(ids)
                    }
                    wrapMode:   Text.WordWrap
                    font.bold:  true
                    color:      IteragriTheme.navy
                }
                QGCLabel {
                    Layout.fillWidth:   true
                    text:               topRightPanel._actionEffect(topRightPanel._pending)
                    wrapMode:           Text.WordWrap
                    font.pointSize:     ScreenTools.smallFontPointSize
                    color:              IteragriTheme.navy
                }
                RowLayout {
                    Layout.fillWidth:   true
                    spacing:            topRightPanel._pad * 0.6

                    ShellButton {
                        Layout.fillWidth:   true
                        text:               qsTr("Batal")
                        variant:            "secondary"
                        onClicked:          topRightPanel._pending = ""
                    }
                    ShellButton {
                        Layout.fillWidth:   true
                        text:               qsTr("Ya, kirim")
                        variant:            topRightPanel._pending === "start" ? "success" : "primary"
                        enabled:            topRightPanel._targets(topRightPanel._pending).length > 0
                        onClicked:          topRightPanel._run(topRightPanel._pending)
                    }
                }
            }
        }
    }

    // header tap: open / close (above the content, header area only)
    QGCMouseArea {
        x:          0
        y:          0
        width:      parent.width
        height:     headerRow.implicitHeight + topRightPanel._pad * 1.4
        onClicked:  topRightPanel.expanded = !topRightPanel.expanded
    }
}
