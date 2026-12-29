#include "CargoPlanCreator.h"

#include "CargoComplexItem.h"
#include "CargoManager.h"
#include "CustomPlugin.h"
#include "MissionController.h"
#include "PlanMasterController.h"
#include "QGCMAVLink.h"
#include "SimpleMissionItem.h"

CargoPlanCreator::CargoPlanCreator(PlanMasterController *planMasterController)
    : PlanCreator(planMasterController,
                  CargoComplexItem::tr(CargoComplexItem::canonicalName),
                  QStringLiteral("/qmlimages/PlanCreator/BlankPlanCreator.png"),
                  QList<QGCMAVLinkTypes::VehicleClass_t>{ QGCMAVLink::VehicleClassMultiRotor, QGCMAVLink::VehicleClassVTOL })
{
}

/// Takeoff (to route height) + "Antar barang". The return to A is part of the cargo item.
void CargoPlanCreator::createPlan(const QGeoCoordinate &mapCenterCoord)
{
    _planMasterController->removeAll();
    SimpleMissionItem *const takeoff = qobject_cast<SimpleMissionItem *>(_missionController->insertTakeoffItem(mapCenterCoord, -1));
    CargoComplexItem *const cargoItem = qobject_cast<CargoComplexItem *>(
        _missionController->insertComplexMissionItem(CargoComplexItem::canonicalName, mapCenterCoord, -1, true /* makeCurrentItem */));
    if (!cargoItem) {
        return;
    }
    const CargoManager *const manager = qobject_cast<CargoManager *>(qobject_cast<CustomPlugin *>(CustomPlugin::instance())->cargo());
    if (manager && (manager->mode() == CargoManager::ModeWaypoint)) {
        cargoItem->setRouteMode(CargoComplexItem::ModeWaypoint);
    }
    if (takeoff) {
        takeoff->altitude()->setRawValue(cargoItem->routeAlt()->rawValue().toDouble());
    }
    _missionController->setCurrentPlanViewSeqNum(cargoItem->sequenceNumber(), true);
    cargoItem->setAddMode(true);   // next tap on the map places the point
}
