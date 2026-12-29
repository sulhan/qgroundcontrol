pragma Singleton

import QtQuick

import QGroundControl

/// Helpers for picking the active drone (toolbar drone list, Aircraft page, fleet panel) and
/// the per-drone colour used everywhere a drone appears (map icon, its plan, badges, legends).
QtObject {
    /// One colour per drone, by System ID (Drone 1 = first colour, repeats after 8). Chosen to
    /// stand out on green fields / satellite imagery and from each other; no green.
    readonly property var palette: [ "#1E88E5", "#FB8C00", "#D81B60", "#8E24AA",
                                     "#FDD835", "#00ACC1", "#E53935", "#795548" ]

    function colorFor(vehicleId) {
        const n = palette.length
        const i = ((Math.max(1, Math.round(vehicleId || 1)) - 1) % n + n) % n
        return palette[i]
    }

    /// Readable text colour on top of colorFor(vehicleId)
    function textColorFor(vehicleId) {
        return colorFor(vehicleId) === "#FDD835" ? "#1b2b34" : "white"
    }

    /// Make `vehicle` the active drone. Same call as QGC's own vehicle selector:
    /// look the drone up by id, then assign MultiVehicleManager.activeVehicle.
    function activate(vehicle) {
        if (!vehicle) {
            return
        }
        const mvm = QGroundControl.multiVehicleManager
        const v = mvm.getVehicleById(vehicle.id)
        if (v && v !== mvm.activeVehicle) {
            mvm.activeVehicle = v
        }
    }

    /// Drones whose messages arrive over the link configuration `linkName`
    function vehiclesOnLink(linkName) {
        const list = []
        const vehicles = QGroundControl.multiVehicleManager.vehicles
        for (let i = 0; i < vehicles.count; i++) {
            const v = vehicles.get(i)
            if (v && v.vehicleLinkManager.linkNames.indexOf(linkName) >= 0) {
                list.push(v)
            }
        }
        return list
    }

    /// "Drone 1, Drone 2" for a link row; "" while nothing is heard on it
    function linkDronesText(linkName) {
        const vs = vehiclesOnLink(linkName)
        return vs.map(v => qsTr("Drone %1").arg(v.id)).join(", ")
    }

    /// Warning when one System ID is heard over several connections: QGC then treats several
    /// drones as one (typical with SITL instances that all keep SYSID 1).
    function sharedIdWarning(vehicle) {
        if (!vehicle) {
            return ""
        }
        const names = vehicle.vehicleLinkManager.linkNames
        if (names.length < 2) {
            return ""
        }
        return qsTr("Drone %1 diterima lewat %2 koneksi (%3). Jika ini drone yang berbeda, System ID-nya sama sehingga dianggap satu drone: set SYSID_THISMAV (ArduPilot 4.6) / MAV_SYSID (4.7) berbeda di tiap drone (1, 2, 3, ...) lalu reboot.")
                    .arg(vehicle.id).arg(names.length).arg(names.join(", "))
    }
}
