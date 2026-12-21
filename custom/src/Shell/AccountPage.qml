import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Account page (content comes with the account backend).
Rectangle {
    color: IteragriTheme.pageBackground

    PageHeader {
        id:             header
        anchors.left:   parent.left
        anchors.right:  parent.right
        anchors.top:    parent.top
        title:          qsTr("Akun")
        subtitle:       qsTr("Profil operator dan perusahaan")
        onBackClicked:  mainWindow.goBack()
    }

    Rectangle {
        anchors.centerIn:   parent
        anchors.verticalCenterOffset: header.height / 2
        width:              Math.min(parent.width - ScreenTools.defaultFontPixelWidth * 4, ScreenTools.defaultFontPixelWidth * 60)
        height:             col.implicitHeight + ScreenTools.defaultFontPixelHeight * 3
        radius:             ScreenTools.defaultFontPixelHeight * 0.8
        color:              IteragriTheme.card
        border.width:       1
        border.color:       IteragriTheme.border

        ColumnLayout {
            id:                 col
            anchors.left:       parent.left
            anchors.right:      parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins:    ScreenTools.defaultFontPixelWidth * 3
            spacing:            ScreenTools.defaultFontPixelHeight

            PlaceholderPanel {
                Layout.fillWidth:   true
                iconSource:         "/iteragri/icons/user.svg"
                title:              qsTr("Halaman akun sedang disiapkan")
                text:               qsTr("Data profil, perusahaan dan lisensi pilot akan tampil di sini setelah server login tersedia.")
            }

            ShellButton {
                Layout.alignment:   Qt.AlignHCenter
                text:               qsTr("Keluar")
                iconSource:         "/iteragri/icons/logout.svg"
                variant:            "secondary"
                onClicked:          mainWindow.showLogin()
            }
        }
    }
}
