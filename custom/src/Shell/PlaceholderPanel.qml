import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// "Coming soon" block: icon, title, text.
ColumnLayout {
    id:         control
    spacing:    ScreenTools.defaultFontPixelHeight * 0.6

    property string iconSource: "/iteragri/icons/info.svg"
    property string title
    property string text

    Rectangle {
        Layout.alignment:       Qt.AlignHCenter
        Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 4
        Layout.preferredHeight: Layout.preferredWidth
        radius:                 width / 2
        color:                  "#e3f3fb"

        QGCColoredImage {
            anchors.centerIn:   parent
            width:              parent.width * 0.5
            height:             width
            source:             control.iconSource
            color:              IteragriTheme.primary
        }
    }

    QGCLabel {
        Layout.fillWidth:       true
        text:                   control.title
        horizontalAlignment:    Text.AlignHCenter
        font.bold:              true
        font.pointSize:         ScreenTools.mediumFontPointSize
        color:                  IteragriTheme.navy
    }

    QGCLabel {
        Layout.fillWidth:       true
        text:                   control.text
        horizontalAlignment:    Text.AlignHCenter
        wrapMode:               Text.WordWrap
        color:                  IteragriTheme.textMuted
    }
}
