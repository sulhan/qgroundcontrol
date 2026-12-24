import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Shown by "Masuk" for missions whose page comes in a later stage (cargo, window cleaning, corridor).
Rectangle {
    id:     page
    color:  IteragriTheme.pageBackground

    property string missionId

    readonly property var _info: ({
        "cargo":    { title: qsTr("Cargo"),           image: "/iteragri/missions/cargo.svg" },
        "window":   { title: qsTr("Window Cleaning"), image: "/iteragri/missions/window.svg" },
        "corridor": { title: qsTr("Corridor"),        image: "/iteragri/missions/corridor.svg" }
    })
    readonly property var _mission: _info[missionId] !== undefined ? _info[missionId] : { title: missionId, image: "" }

    PageHeader {
        id:             header
        anchors.left:   parent.left
        anchors.right:  parent.right
        anchors.top:    parent.top
        title:          page._mission.title
        subtitle:       qsTr("Misi tahap berikutnya")
        onBackClicked:  mainWindow.showHome()
    }

    ColumnLayout {
        anchors.top:                header.bottom
        anchors.bottom:             parent.bottom
        anchors.horizontalCenter:   parent.horizontalCenter
        anchors.margins:            ScreenTools.defaultFontPixelHeight * 2
        width:                      Math.min(parent.width - ScreenTools.defaultFontPixelWidth * 4, ScreenTools.defaultFontPixelWidth * 70)
        spacing:                    ScreenTools.defaultFontPixelHeight

        Image {
            Layout.fillWidth:       true
            Layout.fillHeight:      true
            source:                 page._mission.image
            sourceSize.width:       width
            sourceSize.height:      height
            fillMode:               Image.PreserveAspectFit
            mipmap:                 true
        }

        PlaceholderPanel {
            Layout.fillWidth:   true
            iconSource:         "/iteragri/icons/info.svg"
            title:              qsTr("Halaman misi %1 dikerjakan di tahap berikutnya").arg(page._mission.title)
            text:               qsTr("Tiap misi punya halaman, tombol dan menu sendiri. Untuk saat ini gunakan misi Agriculture.")
        }

        ShellButton {
            Layout.alignment:   Qt.AlignHCenter
            text:               qsTr("Kembali ke Home")
            iconSource:         "/iteragri/icons/arrow-left.svg"
            variant:            "secondary"
            onClicked:          mainWindow.showHome()
        }
    }
}
