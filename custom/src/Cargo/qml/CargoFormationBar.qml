import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Terbang: the uploaded cargo formation. Shows which drones have gathered; "Jalankan" starts the
/// route for all of them at once. After a delivery the drones wait for each other and go on by
/// themselves (CargoFleet). Fleet actions are confirmed by holding the button.
Rectangle {
    id:             control
    implicitWidth:  column.implicitWidth + _pad * 2
    implicitHeight: column.implicitHeight + _pad * 1.6
    radius:         ScreenTools.defaultFontPixelHeight * 0.5
    color:          Qt.rgba(1, 1, 1, 0.94)
    border.width:   1
    border.color:   IteragriTheme.border
    visible:        _fleet !== null && _fleet.active

    property var  _fleet:       QGroundControl.corePlugin.cargo ? QGroundControl.corePlugin.cargo.fleet : null
    property real _pad:         ScreenTools.defaultFontPixelWidth
    property bool _anyFlying:   _fleet !== null && _fleet.members.some(m => m.flying)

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
                text:               qsTr("Formasi · %1").arg(control._fleet ? control._fleet.stateText : "")
                font.bold:          true
                color:              IteragriTheme.navy
            }
            QGCLabel {
                text:               qsTr("Bubarkan")
                font.pointSize:     ScreenTools.smallFontPointSize
                font.underline:     true
                color:              IteragriTheme.primary
                visible:            !control._anyFlying

                QGCMouseArea {
                    anchors.fill:       parent
                    anchors.margins:    -ScreenTools.defaultFontPixelHeight * 0.4
                    onClicked:          control._fleet.disband()
                }
            }
        }

        Row {
            spacing: control._pad * 0.7

            Repeater {
                model: control._fleet ? control._fleet.members : []

                Rectangle {
                    required property var modelData
                    width:          memberRow.implicitWidth + control._pad * 1.4
                    height:         memberRow.implicitHeight + 6
                    radius:         height / 2
                    color:          modelData.waiting ? "#e6f6d3" : "#eef4f7"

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
                            text:               modelData.text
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

            HoldButton {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 22
                text:                   qsTr("Jalankan formasi")
                subText:                qsTr("tahan 1,5 detik")
                enabled:                control._fleet !== null && control._fleet.canGo
                onActivated:            control._fleet.go()
            }
            HoldButton {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 20
                text:                   qsTr("Pulang semua")
                subText:                qsTr("RTL, tahan 1,5 detik")
                baseColor:              IteragriTheme.amber
                enabled:                control._anyFlying
                onActivated:            control._fleet.returnAll()
            }
            HoldButton {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 20
                text:                   qsTr("Lepas semua")
                subText:                qsTr("tahan 1,5 detik")
                baseColor:              IteragriTheme.amber
                enabled:                control._fleet !== null
                onActivated:            control._fleet.releaseAll()
            }
        }
    }
}
