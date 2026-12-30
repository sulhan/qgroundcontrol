import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Top bar of the shell pages (settings, aircraft, log, account, ...):
/// [<]  logo  Title / subtitle  ..........  right content
Rectangle {
    id:             control
    implicitHeight: ScreenTools.toolbarHeight
    color:          IteragriTheme.card

    property string title
    property string subtitle
    property bool   showBack: true
    default property alias rightContent: rightRow.data

    signal backClicked

    Rectangle {
        anchors.left:   parent.left
        anchors.right:  parent.right
        anchors.bottom: parent.bottom
        height:         1
        color:          IteragriTheme.border
    }

    RowLayout {
        anchors.fill:           parent
        anchors.leftMargin:     ScreenTools.defaultFontPixelWidth
        anchors.rightMargin:    ScreenTools.defaultFontPixelWidth
        spacing:                ScreenTools.defaultFontPixelWidth

        // Back
        Rectangle {
            Layout.preferredWidth:  control.height * 0.72
            Layout.preferredHeight: Layout.preferredWidth
            radius:                 width / 2
            color:                  backMouse.pressed ? IteragriTheme.border : IteragriTheme.pageBackground
            visible:                control.showBack

            QGCColoredImage {
                anchors.centerIn:   parent
                width:              parent.width * 0.55
                height:             width
                source:             "/iteragri/icons/arrow-left.svg"
                color:              IteragriTheme.navy
            }

            QGCMouseArea {
                id:             backMouse
                anchors.fill:   parent
                onClicked:      control.backClicked()
            }
        }

        Image {
            Layout.preferredWidth:  control.height * 0.7
            Layout.preferredHeight: Layout.preferredWidth
            source:                 "/iteragri/IteragriLogo.svg"
            sourceSize.width:       width
            sourceSize.height:      height
            fillMode:               Image.PreserveAspectFit
            mipmap:                 true
        }

        ColumnLayout {
            Layout.fillWidth:   true
            spacing:            0

            QGCLabel {
                text:           control.title
                font.pointSize: ScreenTools.largeFontPointSize
                font.bold:      true
                color:          IteragriTheme.navy
                elide:          Text.ElideRight
                Layout.fillWidth: true
            }
            QGCLabel {
                text:           control.subtitle
                font.pointSize: ScreenTools.smallFontPointSize
                color:          IteragriTheme.textMuted
                visible:        text !== ""
                elide:          Text.ElideRight
                Layout.fillWidth: true
            }
        }

        RowLayout {
            id:         rightRow
            spacing:    ScreenTools.defaultFontPixelWidth
        }
    }
}
