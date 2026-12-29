import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Long data strip under the Fly view toolbar (moved up from the bottom telemetry bar).
/// Dark and see-through over the map like DJI, white text with a soft shadow.
/// Every value is always shown, "-" while there is no data:
///   flight: height, distance to home, horizontal / vertical speed, flight time
///   cargo page: payload, deliveries done, winch line, tension, winch state
///   spray:  tank, flow, area, float switch, obstacle, downward radar, breakpoint (AG_* telemetry of
///           the FC script; the downward radar also from ArduPilot's DISTANCE_SENSOR)
Rectangle {
    id:             control
    implicitHeight: flick.contentHeight
    radius:         ScreenTools.defaultFontPixelHeight * 0.45
    color:          IteragriTheme.mapOverlay
    border.width:   1
    border.color:   IteragriTheme.mapOverlayBorder
    clip:           true

    property var vehicle:   QGroundControl.multiVehicleManager.activeVehicle
    property var status:    QGroundControl.corePlugin.profiles ? QGroundControl.corePlugin.profiles.activeStatus : null

    // Never vehicle.getFact() here: QML would own the returned Fact and its garbage collector
    // deletes it after a drone switch (crash). corePlugin.vehicleFact() keeps it C++-owned.
    property var _flightTimeFact: (vehicle && QGroundControl.corePlugin.vehicleFact) ? QGroundControl.corePlugin.vehicleFact(vehicle, "flightTime") : null

    // Spray cells (labels match AgriVehicleStatus::cells())
    readonly property var _sprayTemplate: [
        { label: qsTr("Tangki"),      icon: "tank",       unit: "L" },
        { label: qsTr("Debit"),       icon: "flow",       unit: qsTr("L/mnt") },
        { label: qsTr("Luas"),        icon: "area",       unit: qsTr("ha") },
        { label: qsTr("Pelampung"),   icon: "float",      unit: "" },
        { label: qsTr("Rintangan"),   icon: "radar",      unit: "" },
        { label: qsTr("Radar bawah"), icon: "radar-down", unit: "" },
        { label: qsTr("Titik henti"), icon: "breakpoint", unit: "" }
    ]

    // Cargo cells (labels match CargoVehicleStatus::cells())
    readonly property var _cargoTemplate: [
        { label: qsTr("Muatan"),      icon: "cargo",      unit: "" },
        { label: qsTr("Antar"),       icon: "check-circle", unit: "" },
        { label: qsTr("Tali winch"),  icon: "winch-down", unit: "m" },
        { label: qsTr("Tegangan"),    icon: "speed-v",    unit: "kg" },
        { label: qsTr("Winch"),       icon: "refresh",    unit: "" }
    ]
    readonly property var _template: QGroundControl.corePlugin.profiles && QGroundControl.corePlugin.profiles.selectedProfile === "cargo"
                                     ? _cargoTemplate : _sprayTemplate

    function _factValue(fact) {
        if (!fact) {
            return "-"
        }
        const v = fact.rawValue
        if (v === undefined || v === null || (typeof v === "number" && isNaN(v))) {
            return "-"
        }
        return fact.valueString
    }

    function _flightCell(label, icon, fact, fallbackUnit) {
        return { label: label, icon: icon, value: _factValue(fact), unit: fact ? fact.units : fallbackUnit, level: 0, meter: -1 }
    }

    function _statusCell(label) {
        const cells = status ? status.cells : []
        for (let i = 0; i < cells.length; i++) {
            if (cells[i].label === label) {
                return cells[i]
            }
        }
        return null
    }

    readonly property var _cells: {
        const v = vehicle
        const list = [
            _flightCell(qsTr("Tinggi"),        "altitude",    v ? v.altitudeRelative : null, "m"),
            _flightCell(qsTr("Jarak"),         "distance",    v ? v.distanceToHome   : null, "m"),
            _flightCell(qsTr("Kec. H"),        "speed-h",     v ? v.groundSpeed      : null, "m/s"),
            _flightCell(qsTr("Kec. V"),        "speed-v",     v ? v.climbRate        : null, "m/s"),
            { label: qsTr("Waktu terbang"), icon: "flight-time", value: _flightTimeFact ? _flightTimeFact.valueString : "--:--:--", unit: "", level: 0, meter: -1 }
        ]
        for (let i = 0; i < _template.length; i++) {
            const t = _template[i]
            const c = _statusCell(t.label)
            list.push({ label: t.label, icon: t.icon,
                        value: c ? c.value : "-",
                        unit:  c ? c.unit  : t.unit,
                        level: c ? c.level : 0,
                        meter: c ? c.meter : -1 })
        }
        return list
    }

    Flickable {
        id:                 flick
        anchors.fill:       parent
        contentWidth:       Math.max(width, cellRow.implicitWidth)
        contentHeight:      cellRow.implicitHeight
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior:     Flickable.StopAtBounds
        interactive:        contentWidth > width

        RowLayout {
            id:         cellRow
            width:      flick.contentWidth
            spacing:    0

            Repeater {
                model: control._cells.length

                StripCell {
                    required property int index
                    property var cell: control._cells[index]

                    Layout.fillWidth:   true
                    label:              cell.label
                    iconSource:         "/iteragri/icons/" + cell.icon + ".svg"
                    value:              cell.value
                    unit:               cell.unit
                    level:              cell.level
                    meter:              cell.meter
                    compact:            true
                    dark:               true
                    showSeparator:      index > 0
                }
            }
        }
    }
}
