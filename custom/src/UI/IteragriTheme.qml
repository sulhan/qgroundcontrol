pragma Singleton

import QtQuick

/// Iteragri accent colours (layout colours come from QGCPalette, see CustomPlugin::paletteOverride).
QtObject {
    readonly property color brand:      "#4ec0e0"
    readonly property color primary:    "#1679a8"
    readonly property color navy:       "#0d3b53"
    readonly property color green:      "#94d409"
    readonly property color greenDark:  "#4f8a00"
    readonly property color amber:      "#f5b72a"
    readonly property color amberDark:  "#b57900"
    readonly property color red:        "#d64545"
    readonly property color grey:       "#7f97a5"
    readonly property color panel:      Qt.rgba(1, 1, 1, 0.94)
    readonly property color panelDark:  Qt.rgba(0.06, 0.16, 0.23, 0.92)
    readonly property color border:     "#c9e4f0"

    // MissionVehicleStatus::StateKind
    readonly property int kindNeutral: 0
    readonly property int kindActive:  1
    readonly property int kindWarning: 2
    readonly property int kindReady:   3
    readonly property int kindFault:   4
    readonly property int kindDone:    5

    // MissionVehicleStatus::Confirm
    readonly property int confirmNone:   0
    readonly property int confirmDialog: 1
    readonly property int confirmHold:   2

    /// Dot / accent colour of a status pill
    function kindColor(kind) {
        switch (kind) {
        case kindActive:  return greenDark
        case kindWarning: return amberDark
        case kindReady:   return primary
        case kindFault:   return red
        case kindDone:    return grey
        default:          return grey
        }
    }

    /// Light fill of a status pill
    function kindFill(kind) {
        switch (kind) {
        case kindActive:  return "#e6f6d3"
        case kindWarning: return "#fff1cf"
        case kindReady:   return "#dcf1fa"
        case kindFault:   return "#fbdede"
        default:          return "#eef4f7"
        }
    }

    /// Colour of a telemetry value (MissionVehicleStatus::Level)
    function levelColor(level, normalColor) {
        switch (level) {
        case 1:  return greenDark
        case 2:  return amberDark
        case 3:  return red
        default: return normalColor
        }
    }

    /// Fill colour of the big action button for an icon/action
    function actionColor(actionId) {
        if (actionId === "pause" || actionId === "release") {
            return amber
        }
        return green
    }
}
