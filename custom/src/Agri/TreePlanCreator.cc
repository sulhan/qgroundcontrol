#include "TreePlanCreator.h"

#include "MissionController.h"
#include "PlanMasterController.h"
#include "QGCMAVLink.h"
#include "SimpleMissionItem.h"
#include "TreeSprayComplexItem.h"

TreePlanCreator::TreePlanCreator(PlanMasterController *planMasterController)
    : PlanCreator(planMasterController,
                  TreeSprayComplexItem::tr(TreeSprayComplexItem::canonicalName),
                  QStringLiteral("/qmlimages/PlanCreator/SurveyPlanCreator.png"),
                  QList<QGCMAVLinkTypes::VehicleClass_t>{ QGCMAVLink::VehicleClassMultiRotor })
{
}

void TreePlanCreator::createPlan(const QGeoCoordinate &mapCenterCoord)
{
    _planMasterController->removeAll();
    VisualMissionItem *const takeoffItem = _missionController->insertTakeoffItem(mapCenterCoord, -1);
    VisualMissionItem *const treeItem = _missionController->insertComplexMissionItem(TreeSprayComplexItem::canonicalName, mapCenterCoord, -1, true /* makeCurrentItem */);
    _missionController->insertLandItem(mapCenterCoord, -1);

    // Take off above the canopy (tree height + height above the canopy, 10.5 m by default) before
    // flying to the first tree
    SimpleMissionItem *const takeoff = qobject_cast<SimpleMissionItem *>(takeoffItem);
    TreeSprayComplexItem *const trees = qobject_cast<TreeSprayComplexItem *>(treeItem);
    if (takeoff && trees) {
        takeoff->altitude()->setRawValue(trees->treeHeight()->rawValue().toDouble() + trees->sprayHeight()->rawValue().toDouble());
    }
    if (treeItem) {
        _missionController->setCurrentPlanViewSeqNum(treeItem->sequenceNumber(), true);
    }
}
