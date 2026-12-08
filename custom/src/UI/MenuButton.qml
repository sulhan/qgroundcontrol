import QtQuick

import QGroundControl
import QGroundControl.Controls

/// "⋯" toolbar button that opens the settings drawer.
Item {
    id:             control
    implicitWidth:  Math.max(ScreenTools.minTouchPixels, ScreenTools.defaultFontPixelHeight * 2.4)
    implicitHeight: implicitWidth

    /// page 0 = mission profile, 1 = about
    function openDrawer(page) {
        drawer.currentPage = page
        drawer.open()
    }

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    Rectangle {
        anchors.fill:    parent
        anchors.margins: 2
        radius:          ScreenTools.defaultBorderRadius * 2
        color:           drawer.opened || area.pressed ? qgcPal.windowShade : "transparent"
    }

    QGCColoredImage {
        anchors.centerIn: parent
        width:            parent.width * 0.5
        height:           width
        source:           "/iteragri/icons/more.svg"
        color:            qgcPal.text
    }

    QGCMouseArea {
        id:           area
        anchors.fill: parent
        onClicked:    drawer.opened ? drawer.close() : control.openDrawer(0)
    }

    SettingsDrawer {
        id: drawer
    }
}
