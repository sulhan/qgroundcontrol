import QtQuick

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Log page: the QGroundControl analyze tools (log viewer, onboard logs, GeoTag, MAVLink console,
/// MAVLink inspector, vibration), unchanged.
Rectangle {
    id:     page
    color:  IteragriTheme.pageBackground

    PageHeader {
        id:             header
        anchors.left:   parent.left
        anchors.right:  parent.right
        anchors.top:    parent.top
        title:          qsTr("Log")
        subtitle:       qsTr("Log terbang, log onboard, konsol dan inspeksi MAVLink")
        onBackClicked:  mainWindow.goBack()
    }

    Loader {
        anchors.left:   parent.left
        anchors.right:  parent.right
        anchors.top:    header.bottom
        anchors.bottom: parent.bottom
        source:         "qrc:/qml/QGroundControl/AnalyzeView/AnalyzeView.qml"
    }
}
