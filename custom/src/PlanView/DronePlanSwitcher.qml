import QtQuick

import QGroundControl

/// ITERAGRI: plans per drone for the Plan view (replaces QGC's "Vehicle Changed" question).
///
/// Selecting another drone (Aircraft page, drone selector, fleet panel) asks nothing:
///   - unsent edits of the previous drone are kept as its draft (PlanStore)
///   - the newly selected drone gets, in this order: its draft, the editable copy of the plan it
///     holds (last upload from Iteragri, with the spray area), else the waypoints read from it
///   - a plan made while no drone was connected stays in the editor for the first drone
/// PlanView calls keepPlanOfPreviousDrone() from PlanMasterController.onManagerVehicleChanged,
/// which comes before PlanMasterController replaces the editor content.
QtObject {
    id: control

    required property var planMasterController
    property var planStore: QGroundControl.corePlugin.planStore

    /// A stored plan was put in the editor (PlanView selects its spray area)
    signal planLoaded()

    property int  planVehicleId:        0       ///< drone the editor content belongs to (0: none)
    property var  waitingVehicle:       null    ///< selected drone still downloading its plan
    property bool _keepForNewVehicle:   false   ///< plan made without a drone: stays for the next one

    /// Editor = the plan on the drone (a stored plan opened with loadFromFile counts too)
    readonly property bool planMatchesDrone: {
        const pmc = planMasterController
        // dependencies of the C++ check
        void(pmc.dirtyForUpload + pmc.dirtyForSave + pmc.currentPlanFile + pmc.containsItems + pmc.offline + pmc.syncInProgress)
        void(pmc.managerVehicle)
        return planStore ? planStore.editorMatchesVehicle(pmc) : (!pmc.offline && pmc.containsItems && !pmc.dirtyForUpload)
    }

    /// Upload; the drone's copy is stored when it reports the mission written
    function sendToVehicle() {
        const pmc = planMasterController
        if (planStore && !pmc.offline) {
            planStore.prepareUpload(pmc, pmc.managerVehicle)
        }
        pmc.sendToVehicle()
    }

    function keepPlanOfPreviousDrone() {
        const pmc = planMasterController
        waitingVehicle = null
        _keepForNewVehicle = false
        if (planVehicleId > 0) {
            if (planStore) {
                if (pmc.containsItems && pmc.dirtyForUpload && !planStore.editorIsUploadOf(pmc, planVehicleId)) {
                    planStore.saveDraft(pmc, planVehicleId)
                } else {
                    planStore.clearDraft(planVehicleId)
                }
            }
        } else {
            _keepForNewVehicle = pmc.containsItems && pmc.dirtyForSave
        }
        planVehicleId = 0
        Qt.callLater(showPlanForManagerVehicle)
    }

    function showPlanForManagerVehicle() {
        const pmc = planMasterController
        const v = pmc.managerVehicle
        if (!v || v.isOfflineEditingVehicle) {
            return      // drone lost: the editor keeps its plan, the draft is already stored
        }
        if (!v.initialPlanRequestComplete) {
            waitingVehicle = v
            return
        }
        waitingVehicle = null
        planVehicleId = v.id
        if (_keepForNewVehicle) {
            _keepForNewVehicle = false
            return      // unsaved plan made without a drone: now for this drone (upload when ready)
        }
        let file = ""
        if (planStore) {
            file = planStore.draftFile(v.id)
            if (file === "") {
                file = planStore.uploadedPlanFile(v)
            }
        }
        if (file !== "") {
            pmc.loadFromFile(file)
            planLoaded()
        } else if (pmc.containsItems && pmc.dirtyForUpload) {
            pmc.showPlanFromManagerVehicle()    // editor still held the previous drone's plan
        }
    }

    /// Open a plan file for editing (Rencana tersimpan, Buka file)
    function editPlanFile(file) {
        planMasterController.loadFromFile(file)
        planLoaded()
    }

    /// Put the plan on the drone back in the editor as an editable plan; false if there is none
    function editPlanOnDrone() {
        const file = planStore ? planStore.uploadedPlanFile(planMasterController.managerVehicle) : ""
        if (file !== "") {
            editPlanFile(file)
        }
        return file !== ""
    }

    property Connections _waitingConnections: Connections {
        target: control.waitingVehicle
        function onInitialPlanRequestCompleteChanged() { Qt.callLater(control.showPlanForManagerVehicle) }
    }
}
