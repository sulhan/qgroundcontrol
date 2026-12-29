import QtQuick

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Setting page: the QGroundControl application settings (General, Fly View, Comm Links,
/// Maps, Telemetry, Video, ...), unchanged.
Rectangle {
    id:     page
    color:  IteragriTheme.pageBackground

    function showSettingsPage(settingsPage) {
        if (settingsLoader.item) {
            settingsLoader.item.showSettingsPage(settingsPage)
        }
    }

    PageHeader {
        id:             header
        anchors.left:   parent.left
        anchors.right:  parent.right
        anchors.top:    parent.top
        title:          qsTr("Setting")
        subtitle:       qsTr("Pengaturan aplikasi, koneksi, peta dan video")
        onBackClicked:  mainWindow.goBack()
    }

    Loader {
        id:             settingsLoader
        anchors.left:   parent.left
        anchors.right:  parent.right
        anchors.top:    header.bottom
        anchors.bottom: parent.bottom
        source:         "qrc:/qml/QGroundControl/Controls/AppSettings.qml"
    }
}
