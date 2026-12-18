#include "SprayPlanCreator.h"

#include "MissionController.h"
#include "PlanMasterController.h"
#include "QGCMAVLink.h"
#include "SimpleMissionItem.h"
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
    VisualMissionItem *const sprayItem = _missionController->insertComplexMissionItem(SprayComplexItem::canonicalName, mapCenterCoord, -1, true /* makeCurrentItem */);
    // For multirotors insertLandItem() adds RETURN_TO_LAUNCH
    _missionController->insertLandItem(mapCenterCoord, -1);

    // Take off to the spray height (default 3 m) instead of QGC's default mission altitude (50 m):
    // the drone goes to the field low, as it sprays, instead of climbing to 50 m first.
    SimpleMissionItem *const takeoff = qobject_cast<SimpleMissionItem *>(takeoffItem);
    SprayComplexItem *const spray = qobject_cast<SprayComplexItem *>(sprayItem);
    if (takeoff && spray) {
        takeoff->altitude()->setRawValue(spray->sprayHeight()->rawValue());
    }
    if (takeoffItem) {
        _missionController->setCurrentPlanViewSeqNum(takeoffItem->sequenceNumber(), true);
    }
}
