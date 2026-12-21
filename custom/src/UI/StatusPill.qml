import QtQuick

import QGroundControl
import QGroundControl.Controls

/// Status pill of a mission profile status (MissionVehicleStatus): coloured dot + state text.
Rectangle {
    id:             control
    implicitWidth:  row.implicitWidth + _hPad * 2
    implicitHeight: Math.max(ScreenTools.defaultFontPixelHeight * 1.8, label.implicitHeight + 6)
    radius:         height / 2
    color:          IteragriTheme.kindFill(_kind)
    border.color:   Qt.lighter(IteragriTheme.kindColor(_kind), 1.4)
    border.width:   1
    visible:        status !== null && status !== undefined

    property var  status:   null
    property bool compact:  false

    signal clicked()

    property int  _kind:  status ? status.stateKind : IteragriTheme.kindNeutral
    property real _hPad:  ScreenTools.defaultFontPixelWidth * (compact ? 0.8 : 1.4)

    Row {
        id:               row
        anchors.centerIn: parent
        spacing:          ScreenTools.defaultFontPixelWidth * 0.7

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width:                  ScreenTools.defaultFontPixelHeight * 0.6
            height:                 width
            radius:                 width / 2
            color:                  IteragriTheme.kindColor(control._kind)

            SequentialAnimation on opacity {
                running: control._kind === IteragriTheme.kindActive
                loops:   Animation.Infinite
                alwaysRunToEnd: true
                NumberAnimation { from: 1; to: 0.35; duration: 700 }
                NumberAnimation { from: 0.35; to: 1; duration: 700 }
            }
        }

        QGCLabel {
            id:             label
            anchors.verticalCenter: parent.verticalCenter
            text:           control.status ? control.status.stateText : ""
            font.bold:      true
            font.pointSize: control.compact ? ScreenTools.smallFontPointSize : ScreenTools.defaultFontPointSize
            color:          IteragriTheme.navy
        }
    }

    QGCMouseArea {
        anchors.fill: parent
        onClicked:    control.clicked()
    }
}
