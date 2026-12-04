#include "SprayPlanCreator.h"

#include "MissionController.h"
#include "PlanMasterController.h"
#include "QGCMAVLink.h"
#include "SprayComplexItem.h"

SprayPlanCreator::SprayPlanCreator(PlanMasterController *planMasterController)
    : PlanCreator(planMasterController,
                  SprayComplexItem::tr(SprayComplexItem::canonicalName),
                  QStringLiteral("/qmlimages/PlanCreator/SurveyPlanCreator.png"),
                  QList<QGCMAVLinkTypes::VehicleClass_t>{ QGCMAVLink::VehicleClassMultiRotor })
{
}

void SprayPlanCreator::createPlan(const QGeoCoordinate &mapCenterCoord)
{
    _planMasterController->removeAll();
    VisualMissionItem *const takeoffItem = _missionController->insertTakeoffItem(mapCenterCoord, -1);
    _missionController->insertComplexMissionItem(SprayComplexItem::canonicalName, mapCenterCoord, -1, true /* makeCurrentItem */);
    // For multirotors insertLandItem() adds RETURN_TO_LAUNCH
    _missionController->insertLandItem(mapCenterCoord, -1);
    if (takeoffItem) {
        _missionController->setCurrentPlanViewSeqNum(takeoffItem->sequenceNumber(), true);
    }
}
