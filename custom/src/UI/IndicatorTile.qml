import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Toolbar data indicator: icon + value + caption. Always shown; "--" while there is no data.
Item {
    id:             control
    implicitWidth:  row.implicitWidth + ScreenTools.defaultFontPixelWidth
    implicitHeight: ScreenTools.toolbarHeight

    property string iconSource
    property string value:      "--"
    property string caption
    property bool   available:  false
    property color  accent:     IteragriTheme.navy
    property int    badge:      0          ///< > 0: red counter on the icon

    signal clicked

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    RowLayout {
        id:                     row
        anchors.verticalCenter: parent.verticalCenter
        anchors.horizontalCenter: parent.horizontalCenter
        spacing:                ScreenTools.defaultFontPixelWidth * 0.6
        opacity:                control.available ? 1 : 0.55

        Item {
            Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.5
            Layout.preferredHeight: Layout.preferredWidth

            QGCColoredImage {
                anchors.fill:   parent
                source:         control.iconSource
                color:          control.available ? control.accent : IteragriTheme.grey
            }

            Rectangle {
                anchors.right:  parent.right
                anchors.top:    parent.top
                anchors.rightMargin: -width * 0.35
                anchors.topMargin:   -height * 0.35
                width:          Math.max(height, badgeText.implicitWidth + 6)
                height:         ScreenTools.defaultFontPixelHeight * 0.95
                radius:         height / 2
                color:          IteragriTheme.red
                visible:        control.badge > 0

                QGCLabel {
                    id:                 badgeText
                    anchors.centerIn:   parent
                    text:               control.badge > 99 ? "99+" : control.badge
                    color:              "white"
                    font.pointSize:     ScreenTools.smallFontPointSize
                    font.bold:          true
                }
            }
        }

        ColumnLayout {
            spacing:    0
            visible:    control.value !== "" || control.caption !== ""

            QGCLabel {
                text:           control.value
                font.bold:      true
                color:          IteragriTheme.navy
                visible:        text !== ""
            }
            QGCLabel {
                text:           control.caption
                font.pointSize: ScreenTools.smallFontPointSize
                color:          IteragriTheme.textMuted
                visible:        text !== ""
            }
        }
    }

    QGCMouseArea {
        anchors.fill:   parent
        onClicked:      control.clicked()
    }
}
