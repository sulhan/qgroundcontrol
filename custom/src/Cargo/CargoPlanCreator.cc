#include "CargoPlanCreator.h"

#include "CargoComplexItem.h"
#include "MissionController.h"
#include "PlanMasterController.h"
#include "QGCMAVLink.h"

CargoPlanCreator::CargoPlanCreator(PlanMasterController *planMasterController)
    : PlanCreator(planMasterController,
                  CargoComplexItem::tr(CargoComplexItem::canonicalName),
                  QStringLiteral("/qmlimages/PlanCreator/BlankPlanCreator.png"),
                  QList<QGCMAVLinkTypes::VehicleClass_t>{ QGCMAVLink::VehicleClassMultiRotor, QGCMAVLink::VehicleClassVTOL })
{
}

void CargoPlanCreator::createPlan(const QGeoCoordinate &mapCenterCoord)
{
    _planMasterController->removeAll();
    VisualMissionItem *const takeoffItem = _missionController->insertTakeoffItem(mapCenterCoord, -1);
    _missionController->insertComplexMissionItem(CargoComplexItem::canonicalName, mapCenterCoord, -1, true /* makeCurrentItem */);
    // Multirotor: RETURN_TO_LAUNCH. VTOL: QGC inserts its VTOL landing pattern / RTL.
    _missionController->insertLandItem(mapCenterCoord, -1);
    if (takeoffItem) {
        _missionController->setCurrentPlanViewSeqNum(takeoffItem->sequenceNumber(), true);
    }
}
