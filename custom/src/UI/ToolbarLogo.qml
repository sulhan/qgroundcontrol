import QtQuick

import QGroundControl
import QGroundControl.Controls

/// Iteragri mark at the left of the mission toolbars. Tap: back to the Home page.
Item {
    id:             control
    implicitWidth:  height
    implicitHeight: ScreenTools.toolbarHeight

    Image {
        anchors.centerIn: parent
        width:            parent.height * 0.78
        height:           width
        source:           "/iteragri/IteragriLogo.svg"
        sourceSize.width: width
        fillMode:         Image.PreserveAspectFit
        mipmap:           true
    }

    QGCMouseArea {
        anchors.fill: parent
        onClicked:    mainWindow.showHome()
    }
}
