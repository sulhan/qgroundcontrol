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

    // DJI-style map buttons: dark, semi transparent, white icon
    readonly property color mapButton:          Qt.rgba(0.04, 0.10, 0.14, 0.62)
    readonly property color mapButtonPressed:   Qt.rgba(0.04, 0.10, 0.14, 0.82)
    readonly property color mapButtonChecked:   "#1679a8"
    readonly property color mapButtonBorder:    Qt.rgba(1, 1, 1, 0.22)
    readonly property color mapButtonText:      "#ffffff"

    // Shell pages (login, home, settings, ...)
    readonly property color pageBackground:     "#eaf6fc"
    readonly property color card:               "#ffffff"
    readonly property color textMuted:          "#5f7f91"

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

    /// Telemetry value colour on the dark see-through strip (brighter: readable on dark)
    function levelColorOnDark(level, normalColor) {
        switch (level) {
        case 1:  return "#a8e63c"
        case 2:  return "#ffc844"
        case 3:  return "#ff7a7a"
        default: return normalColor
        }
    }

    /// Dark see-through panel over the map (DJI style)
    readonly property color mapOverlay:       Qt.rgba(0.02, 0.07, 0.11, 0.62)
    readonly property color mapOverlayBorder: Qt.rgba(1, 1, 1, 0.14)

    /// Fill colour of the big action button for an icon/action
    function actionColor(actionId) {
        if (actionId === "pause" || actionId === "release") {
            return amber
        }
        return green
    }
}
