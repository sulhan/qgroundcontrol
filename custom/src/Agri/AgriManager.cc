#include "AgriManager.h"

#include "AgriVehicleStatus.h"
#include "MissionController.h"
#include "MissionItem.h"
#include "QmlObjectListModel.h"
#include "SimpleMissionItem.h"
#include "SprayComplexItem.h"
#include "SprayPlanCreator.h"
#include "SprayPlanner.h"
#include "TreePlanCreator.h"
#include "TreeSprayComplexItem.h"
#include "Vehicle.h"

#include <QtCore/QByteArray>
#include <QtCore/QVariant>
#include <QtPositioning/QGeoCoordinate>

AgriManager::AgriManager(QObject *parent)
    : MissionModule(parent)
{
    (void) connect(this, &MissionModule::vehiclesChanged, this, &AgriManager::readyCountChanged);
}

QStringList AgriManager::complexItemNames() const
{
    return { QString::fromLatin1(SprayComplexItem::canonicalName), QString::fromLatin1(TreeSprayComplexItem::canonicalName) };
}

ComplexMissionItem *AgriManager::createComplexItem(const QString &complexItemType,
                                                   PlanMasterController *masterController,
                                                   bool flyView,
                                                   const QString &kmlOrShpFile)
{
    if ((complexItemType == QLatin1String(SprayComplexItem::canonicalName))
        || (complexItemType == QLatin1String(SprayComplexItem::jsonComplexItemTypeValue))) {
        return new SprayComplexItem(masterController, flyView, kmlOrShpFile);
    }
    if ((complexItemType == QLatin1String(TreeSprayComplexItem::canonicalName))
        || (complexItemType == QLatin1String(TreeSprayComplexItem::jsonComplexItemTypeValue))) {
        return new TreeSprayComplexItem(masterController, flyView);
    }
    return nullptr;
}

QList<PlanCreator *> AgriManager::planCreators(PlanMasterController *planMasterController)
{
    return { new SprayPlanCreator(planMasterController), new TreePlanCreator(planMasterController) };
}

MissionVehicleStatus *AgriManager::createStatus(Vehicle *vehicle)
{
    AgriVehicleStatus *const st = new AgriVehicleStatus(vehicle, this);
    (void) connect(st, &AgriVehicleStatus::stateChanged, this, &AgriManager::readyCountChanged);
    return st;
}

AgriVehicleStatus *AgriManager::_agriStatus(Vehicle *vehicle) const
{
    return qobject_cast<AgriVehicleStatus *>(status(vehicle));
}

int AgriManager::readyCount() const
{
    int count = 0;
    for (MissionVehicleStatus *st : statusList()) {
        const AgriVehicleStatus *const agri = qobject_cast<AgriVehicleStatus *>(st);
        if (agri && agri->canResume()) {
            ++count;
        }
    }
    return count;
}

int AgriManager::resumeAllReady()
{
    int count = 0;
    for (MissionVehicleStatus *st : statusList()) {
        AgriVehicleStatus *const agri = qobject_cast<AgriVehicleStatus *>(st);
        if (agri && agri->canResume()) {
            agri->resume();
            ++count;
        }
    }
    return count;
}

int AgriManager::pauseAll()
{
    int count = 0;
    for (MissionVehicleStatus *st : statusList()) {
        AgriVehicleStatus *const agri = qobject_cast<AgriVehicleStatus *>(st);
        if (agri && agri->telemetryAvailable()) {
            agri->pause();
            ++count;
        }
    }
    return count;
}

void AgriManager::handleMavlinkMessage(Vehicle *vehicle, const mavlink_message_t &message)
{
    if ((message.msgid != MAVLINK_MSG_ID_NAMED_VALUE_FLOAT) && (message.msgid != MAVLINK_MSG_ID_STATUSTEXT)) {
        return;
    }
    // Only accept agri telemetry from the autopilot component of this vehicle
    if (!vehicle || (message.compid != vehicle->defaultComponentId())) {
        return;
    }
    AgriVehicleStatus *const st = _agriStatus(vehicle);
    if (!st) {
        return;
    }

    if (message.msgid == MAVLINK_MSG_ID_STATUSTEXT) {
        // Scripting messages (Lua errors, "AGR: ...") for the script diagnostics
        mavlink_statustext_t statusText{};
        mavlink_msg_statustext_decode(&message, &statusText);
        const qsizetype textLen = qstrnlen(statusText.text, MAVLINK_MSG_STATUSTEXT_FIELD_TEXT_LEN);
        st->handleStatusText(QString::fromLatin1(statusText.text, textLen));
        return;
    }

    mavlink_named_value_float_t nv{};
    mavlink_msg_named_value_float_decode(&message, &nv);
    const qsizetype len = qstrnlen(nv.name, MAVLINK_MSG_NAMED_VALUE_FLOAT_FIELD_NAME_LEN);
    const QString name = QString::fromLatin1(nv.name, len);
    if (!name.startsWith(QLatin1String("AG_"))) {
        return;
    }
    st->handleNamedValue(name, nv.value);
}

QVariantList AgriManager::sprayCoverage(QObject *missionController) const
{
    QVariantList result;
    MissionController *const mc = qobject_cast<MissionController *>(missionController);
    if (!mc) {
        return result;
    }
    QmlObjectListModel *const visualItems = mc->visualItems();
    if (!visualItems) {
        return result;
    }

    std::vector<agri::StoredMissionItem> items;
    items.reserve(static_cast<size_t>(visualItems->count()));
    for (int i = 0; i < visualItems->count(); i++) {
        // Plans read back from a drone are simple items only (complex items exist only in the editor)
        const SimpleMissionItem *const simple = qobject_cast<const SimpleMissionItem *>(visualItems->get(i));
        if (!simple) {
            continue;
        }
        const MissionItem &missionItem = simple->missionItem();
        agri::StoredMissionItem item;
        item.command = static_cast<int>(missionItem.command());
        item.param1  = missionItem.param1();
        const QGeoCoordinate coord = simple->coordinate();
        item.hasPosition = simple->specifiesCoordinate() && coord.isValid();
        item.latitude    = coord.latitude();
        item.longitude   = coord.longitude();
        items.push_back(item);
    }

    for (const agri::GeoPoint &p : agri::sprayedPositions(items)) {
        result.append(QVariant::fromValue(QGeoCoordinate(p.latitude, p.longitude)));
    }
    return result;
}
