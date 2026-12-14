import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

/// List of autopilot parameters edited with the normal QGC fact controls.
/// params: [ { name: "SPRAY_ENABLE", label: "Aktifkan penyemprot" }, ... ]
/// Parameters the vehicle does not have are listed as missing (firmware / feature not enabled).
ColumnLayout {
    id:      control
    spacing: ScreenTools.defaultFontPixelHeight * 0.4

    property string title
    property string note
    property var    params: []

    property var  _vehicle:  QGroundControl.multiVehicleManager.activeVehicle
    property real _editorWidth: ScreenTools.defaultFontPixelWidth * 16

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    FactPanelController { id: controller }

    QGCLabel {
        text:           control.title
        font.bold:      true
        font.pointSize: ScreenTools.mediumFontPointSize
        visible:        text !== ""
    }

    QGCLabel {
        Layout.fillWidth: true
        text:             control.note
        wrapMode:         Text.WordWrap
        font.pointSize:   ScreenTools.smallFontPointSize
        opacity:          0.85
        visible:          text !== ""
    }

    QGCLabel {
        Layout.fillWidth: true
        text:             qsTr("Hubungkan drone untuk mengubah parameter.")
        visible:          !control._vehicle
        wrapMode:         Text.WordWrap
    }

    Rectangle {
        Layout.fillWidth:       true
        Layout.preferredHeight: paramColumn.implicitHeight + 2
        radius:                 ScreenTools.defaultBorderRadius * 2
        color:                  qgcPal.button
        border.color:           qgcPal.windowShadeDark
        border.width:           1
        visible:                !!control._vehicle

        Column {
            id:     paramColumn
            x:      1
            y:      1
            width:  parent.width - 2

            Repeater {
                model: control._vehicle ? control.params : []

                Item {
                    id:     row
                    width:  paramColumn.width
                    height: rowLayout.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.6

                    required property var modelData
                    required property int index

                    property bool _exists: controller.parameterExists(-1, modelData.name)
                    property var  _fact:   _exists ? controller.getParameterFact(-1, modelData.name, false) : null

                    Rectangle {
                        anchors.left:   parent.left
                        anchors.right:  parent.right
                        anchors.top:    parent.top
                        height:         1
                        color:          qgcPal.windowShade
                        visible:        row.index > 0
                    }

                    RowLayout {
                        id:                     rowLayout
                        anchors.left:           parent.left
                        anchors.right:          parent.right
                        anchors.leftMargin:     ScreenTools.defaultFontPixelWidth
                        anchors.rightMargin:    ScreenTools.defaultFontPixelWidth
                        anchors.verticalCenter: parent.verticalCenter
                        spacing:                ScreenTools.defaultFontPixelWidth

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing:          0

                            QGCLabel {
                                Layout.fillWidth: true
                                text:             row.modelData.label
                                font.bold:        true
                                elide:            Text.ElideRight
                            }
                            QGCLabel {
                                text:           row._exists ? row.modelData.name : qsTr("%1 · tidak ada di firmware").arg(row.modelData.name)
                                font.pointSize: ScreenTools.smallFontPointSize
                                font.family:    "monospace"
                                opacity:        0.75
                            }
                        }

                        Loader {
                            Layout.preferredWidth: control._editorWidth
                            active:                row._fact !== null
                            sourceComponent:       (row._fact && row._fact.enumStrings.length > 0) ? comboEditor : textEditor

                            property var _fact: row._fact

                            Component {
                                id: textEditor
                                FactTextField {
                                    fact: parent ? parent._fact : null
                                }
                            }
                            Component {
                                id: comboEditor
                                FactComboBox {
                                    fact: parent ? parent._fact : null
                                }
                            }
                        }
                    }
                }
            }
        }
    }

}
