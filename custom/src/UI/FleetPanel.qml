import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Fleet panel (left side of Fly view, shown with 2+ vehicles): one card per drone with its
/// mission profile status. Tap a card to make that drone the active one.
/// Fleet buttons (press and hold): "Mulai / lanjut" starts the mission of every idle drone and
/// resumes every drone ready after its refill; "Jeda semua".
Rectangle {
    id:             control
    implicitWidth:  ScreenTools.defaultFontPixelWidth * 40
    implicitHeight: Math.min(maxHeight, layout.implicitHeight + _margin * 2)
    radius:         ScreenTools.defaultBorderRadius * 3
    color:          Qt.rgba(qgcPal.window.r, qgcPal.window.g, qgcPal.window.b, 0.94)
    border.color:   qgcPal.windowShadeDark
    border.width:   1

    property real maxHeight: ScreenTools.defaultFontPixelHeight * 40
    property bool expanded:  true

    property var  _profiles:  QGroundControl.corePlugin.profiles
    property var  _vehicles:  QGroundControl.multiVehicleManager.vehicles
    property var  _active:    QGroundControl.multiVehicleManager.activeVehicle
    property real _margin:    ScreenTools.defaultFontPixelWidth
    /// { resume, start, total } for "Mulai / lanjut"
    property var  _go: {
        if (!_profiles) {
            return { resume: 0, start: 0, total: 0 }
        }
        _profiles.revision
        _countTick.tick
        return _profiles.fleetGoCounts()
    }

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    // Profile action availability changes with telemetry; refresh the counter once a second.
    QtObject {
        id: _countTick
        property int tick: 0
    }
    Timer {
        interval:  1000
        running:   control.visible
        repeat:    true
        onTriggered: _countTick.tick++
    }

    DeadMouseArea {
        anchors.fill: parent
    }

    ColumnLayout {
        id:              layout
        anchors.fill:    parent
        anchors.margins: control._margin
        spacing:         control._margin * 0.8

        // ---- header ---------------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing:          control._margin

            QGCColoredImage {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.2
                Layout.preferredHeight: Layout.preferredWidth
                source:                 "/iteragri/icons/drone.svg"
                color:                  qgcPal.text
            }
            QGCLabel {
                Layout.fillWidth: true
                text:             qsTr("Armada · %1 drone").arg(control._vehicles.count)
                font.bold:        true
                font.pointSize:   ScreenTools.mediumFontPointSize
            }
            QGCColoredImage {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight
                Layout.preferredHeight: Layout.preferredWidth
                source:                 control.expanded ? "/iteragri/icons/chev-down.svg" : "/iteragri/icons/chev-right.svg"
                color:                  qgcPal.text

                QGCMouseArea {
                    anchors.fill:    parent
                    anchors.margins: -ScreenTools.defaultFontPixelHeight * 0.5
                    onClicked:       control.expanded = !control.expanded
                }
            }
        }

        // ---- vehicle cards --------------------------------------------------------
        QGCFlickable {
            Layout.fillWidth:       true
            Layout.preferredHeight: Math.min(cardColumn.implicitHeight, control.maxHeight - ScreenTools.defaultFontPixelHeight * 9)
            contentHeight:          cardColumn.implicitHeight
            visible:                control.expanded
            clip:                   true

            Column {
                id:      cardColumn
                width:   parent.width
                spacing: control._margin * 0.8

                Repeater {
                    model: control._vehicles

                    Rectangle {
                        id:     card
                        width:  cardColumn.width
                        height: cardLayout.implicitHeight + control._margin * 1.6
                        radius: ScreenTools.defaultBorderRadius * 2
                        color:  qgcPal.button
                        border.color: _isActive ? IteragriTheme.primary : qgcPal.windowShadeDark
                        border.width: _isActive ? 2 : 1

                        required property var object

                        property var  _vehicle:  object
                        property bool _isActive: control._active === _vehicle
                        property var  _status: {
                            if (!control._profiles) {
                                return null
                            }
                            control._profiles.revision
                            return control._profiles.statusFor(_vehicle)
                        }

                        ColumnLayout {
                            id:              cardLayout
                            anchors.left:    parent.left
                            anchors.right:   parent.right
                            anchors.top:     parent.top
                            anchors.margins: control._margin * 0.8
                            spacing:         control._margin * 0.5

                            RowLayout {
                                Layout.fillWidth: true
                                spacing:          control._margin * 0.7

                                Rectangle {
                                    Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.8
                                    Layout.preferredHeight: Layout.preferredWidth
                                    radius:                 width / 2
                                    color:                  card._vehicle ? DroneUtil.colorFor(card._vehicle.id) : IteragriTheme.grey   // same colour as the map icon

                                    QGCLabel {
                                        anchors.centerIn: parent
                                        text:             card._vehicle ? card._vehicle.id : ""
                                        color:            card._vehicle ? DroneUtil.textColorFor(card._vehicle.id) : "white"
                                        font.bold:        true
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing:          0

                                    QGCLabel {
                                        text:      qsTr("Drone %1").arg(card._vehicle ? card._vehicle.id : "")
                                        font.bold: true
                                    }
                                    QGCLabel {
                                        text:           card._vehicle ? (card._vehicle.flightMode + (card._vehicle.armed ? qsTr(" · armed") : "")) : ""
                                        font.pointSize: ScreenTools.smallFontPointSize
                                        opacity:        0.8
                                    }
                                }

                                StatusPill {
                                    status:  card._status
                                    compact: true
                                    onClicked: DroneUtil.activate(card._vehicle)
                                }
                            }

                            ProfileCells {
                                Layout.fillWidth: true
                                clip:             true
                                status:           card._status
                                maxCells:         3
                                compact:          true
                                visible:          card._status !== null
                            }
                        }

                        QGCMouseArea {
                            anchors.fill: parent
                            z:            -1
                            onClicked:    DroneUtil.activate(card._vehicle)
                        }
                    }
                }
            }
        }

        // ---- fleet actions (press and hold) ----------------------------------------
        HoldButton {
            Layout.fillWidth: true
            text:             qsTr("Mulai / lanjut (%1)").arg(control._go.total)
            subText: {
                var parts = []
                if (control._go.start > 0)  parts.push(qsTr("%1 mulai misi").arg(control._go.start))
                if (control._go.resume > 0) parts.push(qsTr("%1 lanjut setelah refill").arg(control._go.resume))
                return parts.length > 0 ? parts.join(" · ") + qsTr(" · tahan 1,5 detik")
                                        : qsTr("Tidak ada drone siaga / siap lanjut")
            }
            enabled:          control._go.total > 0
            visible:          control.expanded && control._profiles !== null && control._profiles !== undefined
            onActivated:      control._profiles.fleetGo()
        }
        HoldButton {
            Layout.fillWidth: true
            text:             qsTr("Jeda semua")
            subText:          qsTr("Drone yang terbang berhenti di tempat · tahan 0,8 detik")
            holdMs:           800
            baseColor:        IteragriTheme.amber
            visible:          control.expanded && control._profiles !== null && control._profiles !== undefined
            onActivated:      control._profiles.pauseAll()
        }
    }
}
