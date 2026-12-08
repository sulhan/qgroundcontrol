pragma Singleton

import QtQuick
import QtQuick.Controls

import QGroundControl

/// Helpers for MissionVehicleStatus actions (list of { id, text, icon, enabled, confirm, confirmText, toolStrip }).
QtObject {
    /// Action map by id from status.actions (null if missing). Use in bindings on status.actions.
    function find(actions, actionId) {
        if (!actions || actionId === "") {
            return null
        }
        for (var i = 0; i < actions.length; i++) {
            if (actions[i].id === actionId) {
                return actions[i]
            }
        }
        return null
    }

    /// First action flagged for the left tool strip.
    function toolStripAction(actions) {
        if (!actions) {
            return null
        }
        for (var i = 0; i < actions.length; i++) {
            if (actions[i].toolStrip) {
                return actions[i]
            }
        }
        return null
    }

    /// Runs an action with its confirmation. Press-and-hold actions get a Yes/Cancel dialog
    /// here; controls that can show a hold progress call status.triggerAction() themselves.
    function run(owner, status, action) {
        if (!status || !action || !action.enabled) {
            return
        }
        if (action.confirm === 0) {
            status.triggerAction(action.id)
            return
        }
        var text = action.confirmText !== "" ? action.confirmText : qsTr("Jalankan \"%1\"?").arg(action.text)
        QGroundControl.showMessageDialog(owner, action.text, text, Dialog.Yes | Dialog.Cancel,
                                         function() { status.triggerAction(action.id) })
    }
}
