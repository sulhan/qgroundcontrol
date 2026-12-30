import QtQuick

import QGroundControl

/// ITERAGRI: plans per drone for the Plan view (replaces QGC's "Vehicle Changed" question).
///
/// Selecting another drone (Aircraft page, drone selector, fleet panel) asks nothing:
///   - unsent edits of the previous drone are kept as its draft (PlanStore)
///   - the newly selected drone gets, in this order: its draft, the editable copy of the plan it
///     holds (last upload from Iteragri, with the spray area), else the waypoints read from it
///   - a plan made while no drone was connected stays in the editor for the first drone
///   - after "Kosongkan" the editor stays empty for that drone: its plan is not put back by itself
///     (selecting the drone again, link lost and found, late download) until it is asked for with
///     "Tampilkan rencana di drone" or a new plan is uploaded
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
    property var  _cleared:             ({})    ///< drone id -> true: do not show the plan it holds
    property bool _userPlan:            false   ///< the user started or opened a plan since the last drone change
    property bool _editorStale:         false   ///< the editor may still hold the previous drone's plan

    /// Editor = the plan on the drone (a stored plan opened with loadFromFile counts too)
    readonly property bool planMatchesDrone: {
        const pmc = planMasterController
        // dependencies of the C++ check
        void(pmc.dirtyForUpload + pmc.dirtyForSave + pmc.currentPlanFile + pmc.containsItems + pmc.offline + pmc.syncInProgress)
        void(pmc.managerVehicle)
        return planStore ? planStore.editorMatchesVehicle(pmc) : (!pmc.offline && pmc.containsItems && !pmc.dirtyForUpload)
    }

    function _currentId() {
        const pmc = planMasterController
        return !pmc.offline && pmc.managerVehicle ? pmc.managerVehicle.id : 0
    }

    /// "Kosongkan": empty editor, and it stays empty. The plan on the drone is not touched.
    function clearEditor() {
        const id = _currentId()
        if (id > 0) {
            _cleared[id] = true
            if (planStore) {
                planStore.clearDraft(id)
            }
        }
        _userPlan = false
        _editorStale = false
        planMasterController.removeAll()
    }

    /// The user starts a new plan or opens a file: nothing from the drone may replace it
    function startUserPlan() {
        const id = _currentId()
        if (id > 0) {
            _cleared[id] = true
            planVehicleId = id      // kept as its draft when another drone is selected
        }
        _userPlan = true
        _editorStale = false
    }

    /// Put the plan on the drone back in the editor
    function showPlanOnDrone() {
        const id = _currentId()
        if (id > 0) {
            delete _cleared[id]
            _userPlan = false
            if (!editPlanOnDrone()) {
                planMasterController.loadFromVehicle()
            }
        }
    }

    /// Items read from the drone arrived in the editor (PlanView, newItemsFromVehicle)
    function itemsFromVehicle() {
        if (_cleared[_currentId()] && !_userPlan) {
            Qt.callLater(_keepEmpty)
        }
    }
    function _keepEmpty() {
        if (_cleared[_currentId()] && !_userPlan && planMasterController.containsItems) {
            planMasterController.removeAll()
        }
    }

    /// Upload; the drone's copy is stored when it reports the mission written
    function sendToVehicle() {
        const pmc = planMasterController
        delete _cleared[_currentId()]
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
                    if (pmc.containsItems) {
                        delete _cleared[planVehicleId]      // the plan it holds was shown: show it again
                    }
                }
            }
        } else {
            _keepForNewVehicle = pmc.containsItems && pmc.dirtyForSave
        }
        planVehicleId = 0
        _userPlan = false
        _editorStale = true
        if (planStore && !pmc.offline) {
            planStore.takeOverInitialPlan(pmc, pmc.managerVehicle)
        }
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
        const stale = _editorStale
        _editorStale = false
        if (_userPlan) {
            _keepForNewVehicle = false
            return      // started while the drone's plan was still being downloaded
        }
        if (_keepForNewVehicle) {
            _keepForNewVehicle = false
            return      // unsaved plan made without a drone: now for this drone (upload when ready)
        }
        let file = ""
        if (planStore) {
            file = planStore.draftFile(v.id)
            if (file === "" && !_cleared[v.id]) {
                file = planStore.uploadedPlanFile(v)
            }
        }
        if (file !== "") {
            _userPlan = true        // the draft of a drone whose own plan was put away stays
            pmc.loadFromFile(file)
            planLoaded()
        } else if (_cleared[v.id]) {
            if (stale || pmc.containsItems) {
                pmc.removeAll()
            }
        } else {
            pmc.showPlanFromManagerVehicle()    // also when the editor still held the previous drone's plan
        }
    }

    /// Open a plan file for editing (Rencana tersimpan, Buka file)
    function editPlanFile(file) {
        startUserPlan()
        planMasterController.loadFromFile(file)
        planLoaded()
    }

    /// Put the plan on the drone back in the editor as an editable plan; false if there is none
    function editPlanOnDrone() {
        const file = planStore ? planStore.uploadedPlanFile(planMasterController.managerVehicle) : ""
        if (file !== "") {
            planMasterController.loadFromFile(file)
            planLoaded()
        }
        return file !== ""
    }

    property Connections _waitingConnections: Connections {
        target: control.waitingVehicle
        function onInitialPlanRequestCompleteChanged() { Qt.callLater(control.showPlanForManagerVehicle) }
    }
}
