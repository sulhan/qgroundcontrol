import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Cargo menu: how several drones work.
///   Misi sendiri-sendiri   each drone its own plan: tap a drone to plan for it (as for spraying)
///   Formasi (swarm)        2-4 drones fly this route side by side, each with its own load
///   Multi-lift             2-4 drones carry one load together, each on its own rope
Rectangle {
    id:                     control
    implicitHeight:         column.implicitHeight + _pad * 2
    radius:                 ScreenTools.defaultFontPixelHeight * 0.5
    color:                  IteragriTheme.card
    border.width:           1
    border.color:           IteragriTheme.border

    required property var planMasterController
    property var  cargoItem: null

    property var  _fleet:   QGroundControl.corePlugin.cargo.fleet
    property var  _mvm:     QGroundControl.multiVehicleManager
    property real _pad:     ScreenTools.defaultFontPixelWidth

    readonly property int _own:       0
    readonly property int _formation: 1
    readonly property int _together:  2
    property int  _mode:    _fleet.mode
    property var  _lift:    QGroundControl.corePlugin.cargo.lift

    // drones move, connect and get missions without telling this card: refreshed every second
    property int  _tick:    0
    Timer { interval: 1000; repeat: true; running: control.visible; onTriggered: control._tick++ }

    property var    _drones:    { _tick; _mvm.vehicles.count; _mvm.activeVehicle; return _fleet.drones(planMasterController) }
    property var    _ids:       { _tick; _fleet.count; _mvm.vehicles.count; return _fleet.candidateIds(planMasterController) }
    property string _error: {
        _tick; _deps()
        if (!cargoItem || _mode === _own) {
            return ""
        }
        return _mode === _formation ? _fleet.uploadError(planMasterController) : _lift.uploadError(planMasterController)
    }
    property var    _warnings: {
        _tick; _deps()
        if (!cargoItem) {
            return []
        }
        return _mode === _own ? _fleet.routeConflicts(planMasterController)
                              : (_mode === _formation ? _fleet.uploadWarnings(planMasterController) : _lift.uploadWarnings(planMasterController))
    }

    function _deps() {
        return _fleet.count + _fleet.spacing + _fleet.heightStep + _fleet.heading + (_fleet.autoHeading ? 1 : 0)
                + (cargoItem ? cargoItem.pointsRevision : 0)
    }
    function _setMode(mode) {
        _fleet.mode = mode
        if (cargoItem) {
            cargoItem.team = mode
        }
    }

    component Stepper: RowLayout {
        id: stepper
        property string label
        property string text
        signal step(int direction)
        Layout.fillWidth: true
        QGCLabel { Layout.fillWidth: true; text: stepper.label; wrapMode: Text.WordWrap; color: IteragriTheme.navy }
        ShellButton { text: "−"; variant: "secondary"; _minWidth: ScreenTools.defaultFontPixelWidth * 5; onClicked: stepper.step(-1) }
        QGCLabel { Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 9; horizontalAlignment: Text.AlignHCenter; text: stepper.text; font.bold: true; color: IteragriTheme.navy }
        ShellButton { text: "+"; variant: "secondary"; _minWidth: ScreenTools.defaultFontPixelWidth * 5; onClicked: stepper.step(1) }
    }

    ColumnLayout {
        id:                 column
        anchors.left:       parent.left
        anchors.right:      parent.right
        anchors.top:        parent.top
        anchors.margins:    control._pad
        spacing:            control._pad * 0.8

        QGCLabel { text: qsTr("Beberapa drone"); font.bold: true; color: IteragriTheme.navy }

        CargoChoice {
            Layout.fillWidth: true
            columns:          3
            model: [
                { value: control._own,       text: qsTr("Misi sendiri-sendiri"), icon: "drone" },
                { value: control._formation, text: qsTr("Formasi (swarm)"),      icon: "layers" },
                { value: control._together,  text: qsTr("Multi-lift: satu barang bersama"), icon: "cargo" }
            ]
            current:    control._mode
            onPicked:   (value) => control._setMode(value)
        }

        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            font.pointSize:     ScreenTools.smallFontPointSize
            color:              IteragriTheme.textMuted
            text: {
                switch (control._mode) {
                case control._formation: return qsTr("Tiap drone membawa muatannya sendiri lewat rute yang sama, bersebelahan. Semua berkumpul di atas A, berangkat bersama, saling menunggu setelah antar, lalu pulang bersama.")
                case control._together:  return qsTr("Semua drone mengangkat satu barang, masing-masing dengan talinya. Susun drone melingkar dengan muatan di tengah. Jarak antar drone di udara sama dengan jaraknya di darat. Iteragri meneruskan posisi antar drone: aplikasi ini harus tetap terbuka dan terhubung ke semua drone selama terbang.")
                }
                return control._drones.length > 1 ? qsTr("Tiap drone punya rencana sendiri. Ketuk drone untuk menyusun rencananya, upload, lalu ketuk drone berikutnya. Rute drone lain tetap terlihat di peta.")
                                                  : qsTr("Rencana ini untuk satu drone. Hubungkan drone lain untuk memberi tiap drone misinya sendiri.")
            }
        }

        // ---- own missions: pick the drone to plan for ----
        Flow {
            Layout.fillWidth:   true
            visible:            control._mode === control._own && control._drones.length > 1
            spacing:            control._pad * 0.6

            Repeater {
                model: control._mode === control._own ? control._drones : []

                Rectangle {
                    id: chip
                    required property var modelData
                    width:          chipRow.implicitWidth + control._pad * 1.6
                    height:         Math.max(chipRow.implicitHeight + 8, ScreenTools.minTouchPixels * 0.9)
                    radius:         ScreenTools.defaultFontPixelHeight * 0.4
                    color:          modelData.current ? "#e3f3fb" : IteragriTheme.pageBackground
                    border.width:   modelData.current ? 2 : 1
                    border.color:   modelData.current ? DroneUtil.colorFor(modelData.id) : IteragriTheme.border

                    Row {
                        id:                 chipRow
                        anchors.centerIn:   parent
                        spacing:            control._pad * 0.6

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width:  ScreenTools.defaultFontPixelHeight * 1.5
                            height: width
                            radius: width / 2
                            color:  DroneUtil.colorFor(chip.modelData.id)
                            QGCLabel { anchors.centerIn: parent; text: chip.modelData.id; font.bold: true; color: DroneUtil.textColorFor(chip.modelData.id) }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            QGCLabel { text: qsTr("Drone %1").arg(chip.modelData.id); font.bold: true; color: IteragriTheme.navy }
                            QGCLabel {
                                font.pointSize: ScreenTools.smallFontPointSize
                                color:          IteragriTheme.textMuted
                                text: (chip.modelData.waypoints > 0 ? qsTr("misi di drone: %1 titik").arg(chip.modelData.waypoints) : qsTr("belum ada misi"))
                                      + (chip.modelData.current ? qsTr(" · sedang diedit") : "")
                            }
                        }
                    }
                    QGCMouseArea {
                        anchors.fill:   parent
                        onClicked:      DroneUtil.activate(chip.modelData.vehicle)
                    }
                }
            }
        }

        // ---- drones that work together ----
        ColumnLayout {
            Layout.fillWidth:   true
            visible:            control._mode !== control._own
            spacing:            control._pad * 0.8

            RowLayout {
                Layout.fillWidth:   true
                spacing:            control._pad

                CargoChoice {
                    Layout.fillWidth: true
                    columns:          3
                    model:            [ { value: 2, text: qsTr("2 drone") }, { value: 3, text: qsTr("3 drone") }, { value: 4, text: qsTr("4 drone") } ]
                    current:          control._fleet.count
                    onPicked:         (value) => control._fleet.count = value
                }

                // seen from above, front = up; slot 1 = the drone this plan is uploaded to
                Rectangle {
                    Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 6
                    Layout.preferredHeight: ScreenTools.defaultFontPixelHeight * 5
                    radius:                 ScreenTools.defaultFontPixelHeight * 0.4
                    color:                  IteragriTheme.pageBackground

                    // the load
                    Rectangle {
                        anchors.centerIn:   parent
                        visible:            control._mode === control._together
                        width:              ScreenTools.defaultFontPixelHeight * 0.9
                        height:             width
                        color:              IteragriTheme.amber
                    }
                    Repeater {
                        // x, y as part of the box
                        model: control._mode === control._together
                             ? Array.from({ length: control._fleet.count }, (x, i) => [0.5 + 0.32 * Math.sin(2 * Math.PI * i / control._fleet.count), 0.5 - 0.34 * Math.cos(2 * Math.PI * i / control._fleet.count)])
                             : control._fleet.count === 2 ? [ [0.68, 0.5], [0.32, 0.5] ]
                             : (control._fleet.count === 3 ? [ [0.5, 0.28], [0.28, 0.72], [0.72, 0.72] ]
                                                           : [ [0.68, 0.28], [0.32, 0.28], [0.68, 0.72], [0.32, 0.72] ])
                        Rectangle {
                            required property var modelData
                            required property int index
                            width:          ScreenTools.defaultFontPixelHeight * 1.5
                            height:         width
                            radius:         width / 2
                            x:              parent.width * modelData[0] - width / 2
                            y:              parent.height * modelData[1] - height / 2
                            color:          index === 0 ? IteragriTheme.primary : IteragriTheme.card
                            border.width:   1
                            border.color:   IteragriTheme.primary
                            QGCLabel { anchors.centerIn: parent; text: index + 1; font.bold: true; color: index === 0 ? "white" : IteragriTheme.navy }
                        }
                    }
                }
            }

            Stepper {
                visible: control._mode === control._formation
                label:  qsTr("Jarak antar drone")
                text:   qsTr("%1 m").arg(control._fleet.spacing)
                onStep: (direction) => control._fleet.spacing = control._fleet.spacing + direction
            }
            Stepper {
                visible: control._mode === control._formation
                label:  qsTr("Beda tinggi tiap posisi")
                text:   qsTr("%1 m").arg(control._fleet.heightStep)
                onStep: (direction) => control._fleet.heightStep = control._fleet.heightStep + direction
            }
            CargoChoice {
                visible:          control._mode === control._formation
                Layout.fillWidth: true
                columns:          2
                model:            [ { value: true, text: qsTr("Arah depan = menuju titik pertama") }, { value: false, text: qsTr("Arah depan diatur sendiri") } ]
                current:          control._fleet.autoHeading
                onPicked:         (value) => control._fleet.autoHeading = value
            }
            Stepper {
                visible: control._mode === control._formation && !control._fleet.autoHeading
                label:   qsTr("Arah depan (0 = utara)")
                text:    qsTr("%1°").arg(control._fleet.heading)
                onStep:  (direction) => control._fleet.heading = control._fleet.heading + direction * 5
            }
            QGCLabel {
                Layout.fillWidth:   true
                wrapMode:           Text.WordWrap
                font.pointSize:     ScreenTools.smallFontPointSize
                color:              IteragriTheme.textMuted
                text: control._ids.length > 0
                      ? (control._mode === control._together ? qsTr("Drone yang dipakai: %1. Ketua = Drone %2 (yang dipilih).") : qsTr("Drone yang dipakai: %1. Posisi 1 = Drone %2 (yang dipilih).")).arg(control._ids.join(", ")).arg(control._ids[0])
                      : qsTr("Belum ada drone terhubung.")
            }
            QGCLabel {
                Layout.fillWidth:   true
                wrapMode:           Text.WordWrap
                visible:            control._error !== ""
                color:              IteragriTheme.red
                font.bold:          true
                text:               control._error
            }
        }

        Repeater {
            model: control._warnings
            QGCLabel {
                required property string modelData
                Layout.fillWidth:   true
                wrapMode:           Text.WordWrap
                font.pointSize:     ScreenTools.smallFontPointSize
                color:              IteragriTheme.amberDark
                text:               "● " + modelData
            }
        }
    }
}
