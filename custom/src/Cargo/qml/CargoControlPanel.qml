import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Terbang, cargo page: gripper and winch of the active drone, in every mode.
///   Kunci            locks the gripper now
///   Lepas            asks for confirmation on the big round button (hold), as every action
///   Gulung / Ulur    the winch runs while the button is held and stops when it is let go
Rectangle {
    id:             control
    implicitWidth:  row.implicitWidth + _pad * 2
    implicitHeight: row.implicitHeight + _pad * 1.4
    radius:         ScreenTools.defaultFontPixelHeight * 0.5
    color:          IteragriTheme.mapOverlay
    border.width:   1
    border.color:   IteragriTheme.mapOverlayBorder

    property var  status: null              ///< CargoVehicleStatus of the active drone

    property real _pad:   ScreenTools.defaultFontPixelWidth
    property real _btn:   Math.max(ScreenTools.defaultFontPixelHeight * 2.6, ScreenTools.minTouchPixels)
    property bool _ready: status !== null && status !== undefined
    property bool _winch: _ready && status.telemetryAvailable && status.winchAvailable
    property int  _jog:   0                 ///< 1 down, -1 up, 0 none

    readonly property string _payloadText: {
        if (!_ready)                         return qsTr("Tidak ada drone")
        if (status.gripperState === 1)       return qsTr("Terkunci")
        if (status.gripperState === 0)       return qsTr("Terbuka")
        if (status.gripperState === 2)       return qsTr("Bergerak…")
        return qsTr("Belum diketahui")
    }

    function _startJog(direction) {
        _jog = direction
        status.winchJog(direction > 0)
        jogTimer.start()
    }
    function _stopJog() {
        if (_jog !== 0) {
            _jog = 0
            jogTimer.stop()
            if (_ready) {
                status.winchStop()
            }
        }
    }
    // The drone the winch belongs to must get the stop, also when another one is selected meanwhile
    property var _lastStatus: null
    onStatusChanged: {
        if (_jog !== 0 && _lastStatus) {
            _lastStatus.winchStop()
            _jog = 0
            jogTimer.stop()
        }
        _lastStatus = status
    }
    onVisibleChanged: if (!visible) _stopJog()

    Timer {
        id:          jogTimer
        interval:    500
        repeat:      true
        onTriggered: if (control._ready) control.status.winchJog(control._jog > 0)
    }

    DeadMouseArea { anchors.fill: parent }

    component PanelButton: Column {
        id: pb
        property string icon
        property string text
        property color  accent: "white"
        property bool   strong: false       ///< coloured ring
        property bool   held:   false
        signal clicked()
        signal pressStart()
        signal pressEnd()
        spacing: 1
        opacity: enabled ? 1 : 0.35

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width:          control._btn
            height:         width
            radius:         width / 2
            color:          pbMouse.pressed || pb.held ? IteragriTheme.mapButtonChecked : IteragriTheme.mapButton
            border.width:   pb.strong ? 2 : 1
            border.color:   pb.strong ? pb.accent : IteragriTheme.mapButtonBorder

            QGCColoredImage {
                anchors.centerIn:   parent
                width:              parent.width * 0.52
                height:             width
                source:             "/iteragri/icons/" + pb.icon + ".svg"
                color:              pb.accent
            }
            QGCMouseArea {
                id:             pbMouse
                anchors.fill:   parent
                onClicked:      pb.clicked()
                onPressed:      pb.pressStart()
                onReleased:     pb.pressEnd()
                onCanceled:     pb.pressEnd()
            }
        }
        QGCLabel {
            anchors.horizontalCenter: parent.horizontalCenter
            text:           pb.text
            color:          "white"
            font.pointSize: ScreenTools.smallFontPointSize
            font.bold:      true
        }
    }

    component Value: Column {
        property string label
        property string value
        property color  valueColor: "white"
        QGCLabel { text: parent.label; color: "#b9d3df"; font.pointSize: ScreenTools.smallFontPointSize }
        QGCLabel { text: parent.value; color: parent.valueColor; font.bold: true }
    }

    RowLayout {
        id:                 row
        anchors.centerIn:   parent
        spacing:            control._pad * 1.2

        Value {
            Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 14
            label:      qsTr("Muatan")
            value:      control._payloadText
            valueColor: control._ready && control.status.gripperState === 1 ? "#a8e63c"
                                                                              : (control._ready && control.status.gripperState === 0 ? "#ffc844" : "white")
        }
        PanelButton {
            icon:       "grab"
            text:       qsTr("Kunci")
            enabled:    control._ready
            onClicked:  control.status.grabPayload()
        }
        PanelButton {
            icon:       "release"
            text:       qsTr("Lepas")
            accent:     "#ffc844"
            strong:     true
            enabled:    control._ready
            onClicked:  ProfileActions.request(control.status, ProfileActions.find(control.status.actions, "release"))
        }

        Rectangle { Layout.preferredWidth: 1; Layout.fillHeight: true; color: IteragriTheme.mapOverlayBorder; visible: control._winch }

        Value {
            Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 13
            visible:    control._winch
            label:      control._ready ? control.status.winchStateText : ""
            value:      control._winch && isFinite(control.status.lineLength)
                        ? qsTr("Tali %1 m").arg(control.status.lineLength.toLocaleString(Qt.locale("id_ID"), "f", 1)) : qsTr("Tali -")
            valueColor: control._winch && control.status.lineLength > 0.3 ? "#ffc844" : "white"
        }
        PanelButton {
            icon:           "winch-up"
            text:           qsTr("Gulung")
            visible:        control._winch
            held:           control._jog < 0
            onPressStart:   control._startJog(-1)
            onPressEnd:     control._stopJog()
        }
        PanelButton {
            icon:           "winch-down"
            text:           qsTr("Ulur")
            visible:        control._winch
            held:           control._jog > 0
            onPressStart:   control._startJog(1)
            onPressEnd:     control._stopJog()
        }
    }
}
