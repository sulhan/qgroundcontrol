import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Fly view notice for the no-fly zones (zona larangan) of the active drone, from
/// QGroundControl.corePlugin.noFly (NoFlyGuard):
///  - "restart FC" after Iteragri switched on Dijkstra path planning (OA_TYPE), with the restart
///    button (only while disarmed; the FC refuses arming until then)
///  - "waits for landing" when the drone was armed when its zones arrived
///  - firmware without a path planner
/// Hidden when the zones are fully in force or the drone has none. Same dark see-through style
/// as the data strip, amber edge.
Rectangle {
    id:             root
    implicitWidth:  row.implicitWidth + ScreenTools.defaultFontPixelWidth * 2.4
    implicitHeight: row.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.8
    radius:         ScreenTools.defaultFontPixelHeight * 0.5
    color:          IteragriTheme.mapOverlay
    border.width:   1
    border.color:   IteragriTheme.amber
    visible:        _text !== ""

    property var    vehicle:    QGroundControl.multiVehicleManager.activeVehicle
    property real   maxWidth:   ScreenTools.defaultFontPixelWidth * 110   ///< the text wraps to stay inside
    property var    _noFly:     QGroundControl.corePlugin.noFly
    property int    _rev:       _noFly ? _noFly.revision : 0
    property string _text:      { const r = _rev; return (_noFly && vehicle) ? _noFly.notice(vehicle) : "" }
    property bool   _reboot:    { const r = _rev; return (_noFly && vehicle) ? _noFly.rebootPending(vehicle) : false }
    property bool   _armed:     vehicle ? vehicle.armed : false

    RowLayout {
        id:                 row
        anchors.centerIn:   parent
        spacing:            ScreenTools.defaultFontPixelWidth

        QGCColoredImage {
            Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.2
            Layout.preferredHeight: Layout.preferredWidth
            source:                 "/iteragri/icons/shield.svg"
            color:                  IteragriTheme.levelColorOnDark(2, "white")
        }

        QGCLabel {
            Layout.maximumWidth:    Math.max(ScreenTools.defaultFontPixelWidth * 20,
                                             root.maxWidth - ScreenTools.defaultFontPixelWidth * 6 - (root._reboot ? btnLabel.implicitWidth + ScreenTools.defaultFontPixelWidth * 3.4 : 0))
            text:                   root._text
            wrapMode:               Text.WordWrap
            font.bold:              true
            color:                  "white"
            style:                  Text.Raised
            styleColor:             Qt.rgba(0, 0, 0, 0.55)
        }

        Rectangle {
            visible:                root._reboot
            Layout.preferredHeight: ScreenTools.defaultFontPixelHeight * 1.9
            Layout.preferredWidth:  btnLabel.implicitWidth + ScreenTools.defaultFontPixelWidth * 2.4
            radius:                 height / 2
            color:                  root._armed ? Qt.rgba(1, 1, 1, 0.2)
                                                : (btnMouse.pressed ? IteragriTheme.amber : IteragriTheme.levelColorOnDark(2, "white"))

            QGCLabel {
                id:                 btnLabel
                anchors.centerIn:   parent
                text:               root._armed ? qsTr("Restart FC setelah mendarat") : qsTr("Restart FC")
                font.bold:          true
                color:              root._armed ? "white" : IteragriTheme.navy
            }

            QGCMouseArea {
                id:             btnMouse
                anchors.fill:   parent
                enabled:        !root._armed
                onClicked:      root._noFly.rebootVehicle(root.vehicle)
            }
        }
    }
}
