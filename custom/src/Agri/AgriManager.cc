#include "AgriManager.h"

#include "AgriVehicleStatus.h"
#include "SprayComplexItem.h"
#include "SprayPlanCreator.h"
#include "Vehicle.h"

#include <QtCore/QByteArray>

AgriManager::AgriManager(QObject *parent)
    : MissionModule(parent)
{
    (void) connect(this, &MissionModule::vehiclesChanged, this, &AgriManager::readyCountChanged);
}

QStringList AgriManager::complexItemNames() const
{
    return { QString::fromLatin1(SprayComplexItem::canonicalName) };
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
    return nullptr;
}

QList<PlanCreator *> AgriManager::planCreators(PlanMasterController *planMasterController)
{
    return { new SprayPlanCreator(planMasterController) };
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
