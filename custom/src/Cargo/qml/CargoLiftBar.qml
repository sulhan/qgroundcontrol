import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Terbang: multi-lift, several drones carry one load (CargoLift). Shown while a leader reports.
/// Every button is for all drones together; the buttons of a single drone are hidden meanwhile.
Rectangle {
    id:             control
    implicitWidth:  column.implicitWidth + _pad * 2
    implicitHeight: column.implicitHeight + _pad * 1.6
    radius:         ScreenTools.defaultFontPixelHeight * 0.5
    color:          Qt.rgba(1, 1, 1, 0.95)
    border.width:   _lift !== null && _lift.stopped ? 2 : 1
    border.color:   _lift !== null && _lift.stopped ? IteragriTheme.amber : IteragriTheme.border
    visible:        _lift !== null && _lift.active

    property var  _lift:    QGroundControl.corePlugin.cargo ? QGroundControl.corePlugin.cargo.lift : null
    property real _pad:     ScreenTools.defaultFontPixelWidth
    property int  _phase:   visible ? _lift.phase : 0
    /// load on the ropes
    property bool _loaded:  _phase >= 3 && _phase <= 5
    property bool _flying:  _phase > 0

    DeadMouseArea { anchors.fill: parent }

    ColumnLayout {
        id:                 column
        anchors.centerIn:   parent
        spacing:            control._pad * 0.7

        RowLayout {
            Layout.fillWidth:   true
            spacing:            control._pad

            QGCLabel {
                Layout.fillWidth:   true
                text:               control.visible ? qsTr("Multi-lift · %1").arg(control._lift.stateText) : ""
                font.bold:          true
                color:              control.visible && control._lift.stopped ? IteragriTheme.amberDark : IteragriTheme.navy
            }
            QGCLabel {
                visible:    control.visible && control._lift.minDistance > 0
                text:       control.visible ? qsTr("jarak terdekat %1 m").arg(control._lift.minDistance.toLocaleString(Qt.locale("id_ID"), "f", 1)) : ""
                color:      IteragriTheme.navy
            }
            QGCLabel {
                text:               qsTr("Bubarkan")
                font.pointSize:     ScreenTools.smallFontPointSize
                font.underline:     true
                color:              IteragriTheme.primary
                visible:            !control._flying

                QGCMouseArea {
                    anchors.fill:       parent
                    anchors.margins:    -ScreenTools.defaultFontPixelHeight * 0.4
                    onClicked:          control._lift.disband()
                }
            }
        }

        Row {
            spacing: control._pad * 0.7

            Repeater {
                model: control.visible ? control._lift.members : []

                Rectangle {
                    required property var modelData
                    width:          memberRow.implicitWidth + control._pad * 1.4
                    height:         memberRow.implicitHeight + 6
                    radius:         height / 2
                    color:          modelData.warn ? "#ffe3b8" : "#eef4f7"

                    Row {
                        id:                 memberRow
                        anchors.centerIn:   parent
                        spacing:            control._pad * 0.5

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width:  ScreenTools.defaultFontPixelHeight * 1.1
                            height: width
                            radius: width / 2
                            color:  DroneUtil.colorFor(modelData.id)

                            QGCLabel {
                                anchors.centerIn:   parent
                                text:               modelData.id
                                font.bold:          true
                                font.pointSize:     ScreenTools.smallFontPointSize
                                color:              DroneUtil.textColorFor(modelData.id)
                            }
                        }
                        QGCLabel {
                            anchors.verticalCenter: parent.verticalCenter
                            text:               (modelData.leader ? qsTr("ketua · ") : "") + modelData.text
                            font.pointSize:     ScreenTools.smallFontPointSize
                            color:              IteragriTheme.navy
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth:   true
            spacing:            control._pad * 0.7

            ShellButton {
                visible:    !control._flying
                text:       qsTr("Kunci semua gripper")
                iconSource: "/iteragri/icons/grab.svg"
                variant:    "secondary"
                onClicked:  control._lift.lockAll()
            }
            HoldButton {
                visible:                !control._flying
                Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 22
                text:                   qsTr("Angkat bersama")
                subText:                qsTr("tahan 1,5 detik")
                onActivated:            control._lift.start()
            }
            HoldButton {
                visible:                control._flying && control._phase >= 2 && control._phase <= 8
                Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 18
                text:                   control.visible && control._lift.paused ? qsTr("Lanjut") : qsTr("Jeda")
                subText:                control.visible && control._lift.paused ? qsTr("tahan 1,5 detik") : qsTr("tahan 0,8 detik")
                holdMs:                 control.visible && control._lift.paused ? 1500 : 800
                baseColor:              control.visible && control._lift.paused ? IteragriTheme.green : IteragriTheme.amber
                onActivated:            control._lift.paused ? control._lift.resume() : control._lift.pause()
            }
            HoldButton {
                visible:                control._phase === 3 || control._phase === 4
                Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 20
                text:                   qsTr("Turunkan di sini")
                subText:                qsTr("lalu lepas, tahan 1,5 detik")
                baseColor:              IteragriTheme.amber
                onActivated:            control._lift.lowerHere()
            }
            HoldButton {
                visible:                control._phase === 4
                Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 20
                text:                   qsTr("Bawa kembali ke A")
                subText:                qsTr("dengan muatan, tahan 1,5 detik")
                baseColor:              IteragriTheme.amber
                onActivated:            control._lift.bringBack()
            }
            HoldButton {
                visible:                !control._flying || control._phase <= 6
                Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 20
                text:                   qsTr("Lepas SEKARANG")
                subText:                control._loaded ? qsTr("muatan jatuh, tahan 1,5 detik") : qsTr("semua gripper, tahan 1,5 detik")
                baseColor:              control._loaded ? "#e57373" : IteragriTheme.amber
                onActivated:            control._lift.releaseAll()
            }
        }
    }
}
