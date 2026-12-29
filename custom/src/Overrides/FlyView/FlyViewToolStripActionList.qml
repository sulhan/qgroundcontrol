// ITERAGRI override of QGroundControl src/FlyView/FlyViewToolStripActionList.qml (base: Stable_V5.1 8229b89).
// Adds the tool strip action of the active mission profile (agri "Refill sekarang",
// cargo "Lepas muatan", ...), confirmed on the big round button. Changes are marked "ITERAGRI:".

import QtQml.Models

import QGroundControl
import QGroundControl.Controls
import QGroundControl.Viewer3D
// ITERAGRI: sibling types (GuidedAction*, ...) need an explicit import from this location
import QGroundControl.FlyView
import Iteragri.UI

ToolStripActionList {
    id: _root

    signal displayPreFlightChecklist

    model: [
        Viewer3DShowAction { },
        PreFlightCheckListShowAction { onTriggered: displayPreFlightChecklist() },
        GuidedActionTakeoff { },
        GuidedActionLand { },
        GuidedActionRTL { },
        GuidedActionPause { },
        // ITERAGRI: mission profile action for the active vehicle
        ToolStripAction {
            property var _profiles: QGroundControl.corePlugin.profiles
            property var _status:   _profiles ? _profiles.activeStatus : null
            property var _action:   _status ? ProfileActions.toolStripAction(_status.actions) : null

            objectName: "iteragriProfileAction"
            text:       _action ? _action.text : ""
            iconSource: _action ? _action.icon : ""
            visible:    _action !== null
            enabled:    _action !== null && _action.enabled
            // ITERAGRI: confirmed by press-and-hold on the big round button (BigActionButton)
            onTriggered: ProfileActions.request(_status, _action)
        },
        FlyViewAdditionalActionsButton { },
        // ITERAGRI: the cargo page has its own gripper panel
        FlyViewGripperButton { visible: _gripperAvailable && mainWindow.currentMission !== "cargo" }
    ]
}
