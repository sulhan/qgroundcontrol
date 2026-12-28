import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Parameter check list of a calibration step: label, name, value on the drone and whether it
/// matches the wiring (expect). rows: [ { name, label, expect (optional), decimals (optional) } ]
ColumnLayout {
    id:      list
    spacing: 0

    property var cal            // AgriCalibrationPage
    property var rows: []

    Repeater {
        model: list.rows

        Rectangle {
            id:                     row
            Layout.fillWidth:       true
            Layout.preferredHeight: rowLayout.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.5
            color:                  index % 2 ? "transparent" : Qt.rgba(0.09, 0.47, 0.66, 0.05)

            required property var modelData
            required property int index

            readonly property bool   _exists:  { list.cal.revision; return list.cal.exists(modelData.name) }
            readonly property real   _value:   _exists ? list.cal.value(modelData.name) : NaN
            readonly property bool   _hasWant: modelData.expect !== undefined
            readonly property bool   _match:   _exists && (!_hasWant || Math.abs(_value - modelData.expect) < 1e-6)

            RowLayout {
                id:                     rowLayout
                anchors.left:           parent.left
                anchors.right:          parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin:     ScreenTools.defaultFontPixelWidth
                anchors.rightMargin:    ScreenTools.defaultFontPixelWidth
                spacing:                ScreenTools.defaultFontPixelWidth

                ColumnLayout {
                    Layout.fillWidth:   true
                    spacing:            0
                    QGCLabel {
                        Layout.fillWidth:   true
                        text:               row.modelData.label
                        color:              IteragriTheme.navy
                        elide:              Text.ElideRight
                    }
                    QGCLabel {
                        text:               row.modelData.name
                        font.family:        "monospace"
                        font.pointSize:     ScreenTools.smallFontPointSize
                        color:              IteragriTheme.textMuted
                    }
                }
                QGCLabel {
                    text:               row._exists ? list.cal.fmtValue(row._value, row.modelData.decimals) : qsTr("belum ada")
                    font.bold:          row._exists
                    color:              row._exists ? IteragriTheme.navy : IteragriTheme.textMuted
                }
                QGCLabel {
                    Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 12
                    horizontalAlignment:    Text.AlignRight
                    text:                   !row._exists ? "—"
                                                         : (row._match ? (row._hasWant ? qsTr("✓ sesuai") : "")
                                                                       : qsTr("wiring: %1").arg(list.cal.fmtValue(row.modelData.expect, row.modelData.decimals)))
                    color:                  row._match ? IteragriTheme.greenDark : IteragriTheme.amberDark
                    font.pointSize:         ScreenTools.smallFontPointSize
                    font.bold:              true
                }
            }
        }
    }
}
