import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Labeled input of the login / register pages: label above, icon left, optional eye toggle.
ColumnLayout {
    id:         control
    spacing:    ScreenTools.defaultFontPixelHeight * 0.3

    property string label
    property string placeholder
    property string iconSource
    property bool   password:   false
    property alias  text:       field.text
    property alias  field:      field
    default property alias trailing: trailingRow.data

    signal accepted

    property bool _reveal: false

    QGCLabel {
        text:           control.label
        font.bold:      true
        font.pointSize: ScreenTools.smallFontPointSize
        color:          IteragriTheme.navy
        visible:        text !== ""
    }

    Rectangle {
        Layout.fillWidth:       true
        Layout.preferredHeight: Math.max(ScreenTools.defaultFontPixelHeight * 2.6, ScreenTools.minTouchPixels * 0.85)
        radius:                 height * 0.2
        color:                  IteragriTheme.card
        border.width:           field.activeFocus ? 2 : 1
        border.color:           field.activeFocus ? IteragriTheme.brand : IteragriTheme.border

        RowLayout {
            anchors.fill:           parent
            anchors.leftMargin:     ScreenTools.defaultFontPixelWidth
            anchors.rightMargin:    ScreenTools.defaultFontPixelWidth * 0.6
            spacing:                ScreenTools.defaultFontPixelWidth * 0.8

            QGCColoredImage {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.1
                Layout.preferredHeight: Layout.preferredWidth
                source:                 control.iconSource
                color:                  IteragriTheme.textMuted
                visible:                control.iconSource !== ""
            }

            TextField {
                id:                     field
                Layout.fillWidth:       true
                Layout.fillHeight:      true
                placeholderText:        control.placeholder
                placeholderTextColor:   "#9db3c0"
                color:                  IteragriTheme.navy
                font.pointSize:         ScreenTools.defaultFontPointSize
                font.family:            ScreenTools.normalFontFamily
                echoMode:               (control.password && !control._reveal) ? TextInput.Password : TextInput.Normal
                verticalAlignment:      TextInput.AlignVCenter
                selectByMouse:          true
                background:             Item { }
                leftPadding:            0
                rightPadding:           0
                onAccepted:             control.accepted()
            }

            // Show / hide password
            Item {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.8
                Layout.fillHeight:      true
                visible:                control.password

                QGCColoredImage {
                    anchors.centerIn:   parent
                    width:              ScreenTools.defaultFontPixelHeight * 1.15
                    height:             width
                    source:             control._reveal ? "/iteragri/icons/eye-off.svg" : "/iteragri/icons/eye.svg"
                    color:              IteragriTheme.textMuted
                }
                QGCMouseArea {
                    anchors.fill:   parent
                    onClicked:      control._reveal = !control._reveal
                }
            }

            RowLayout {
                id:         trailingRow
                spacing:    ScreenTools.defaultFontPixelWidth * 0.5
            }
        }
    }
}
