import QtQuick

import QGroundControl
import QGroundControl.Controls

/// Row of StripCells from status.cells (MissionVehicleStatus).
Row {
    id: control

    property var  status:     null
    property int  maxCells:   -1        ///< -1 = all
    property bool compact:    false
    property bool firstSeparator: false

    property var _cells: status ? status.cells : []

    Repeater {
        model: control.maxCells < 0 ? control._cells : control._cells.slice(0, control.maxCells)

        StripCell {
            required property var modelData
            required property int index

            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            label:         modelData.label
            value:         modelData.value
            unit:          modelData.unit
            level:         modelData.level
            meter:         modelData.meter
            compact:       control.compact
            showSeparator: index > 0 || control.firstSeparator
        }
    }
}
