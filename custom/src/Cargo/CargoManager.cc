#include "CargoManager.h"

#include "CargoComplexItem.h"
#include "CargoPlanCreator.h"
#include "CargoVehicleStatus.h"
#include "Vehicle.h"

#include <QtCore/QByteArray>

CargoManager::CargoManager(QObject *parent)
    : MissionModule(parent)
{
}

QStringList CargoManager::complexItemNames() const
{
    return { QString::fromLatin1(CargoComplexItem::canonicalName) };
}

ComplexMissionItem *CargoManager::createComplexItem(const QString &complexItemType,
                                                    PlanMasterController *masterController,
                                                    bool flyView,
                                                    const QString & /*kmlOrShpFile*/)
{
    if ((complexItemType == QLatin1String(CargoComplexItem::canonicalName))
        || (complexItemType == QLatin1String(CargoComplexItem::jsonComplexItemTypeValue))) {
        return new CargoComplexItem(masterController, flyView);
    }
    return nullptr;
}

QList<PlanCreator *> CargoManager::planCreators(PlanMasterController *planMasterController)
{
    return { new CargoPlanCreator(planMasterController) };
}

MissionVehicleStatus *CargoManager::createStatus(Vehicle *vehicle)
{
    return new CargoVehicleStatus(vehicle, this);
}

void CargoManager::handleMavlinkMessage(Vehicle *vehicle, const mavlink_message_t &message)
{
    if (!vehicle || (message.compid != vehicle->defaultComponentId())) {
        return;
    }
    CargoVehicleStatus *const st = qobject_cast<CargoVehicleStatus *>(status(vehicle));
    if (!st) {
        return;
    }

    switch (message.msgid) {
    case MAVLINK_MSG_ID_WINCH_STATUS: {
        mavlink_winch_status_t ws{};
        mavlink_msg_winch_status_decode(&message, &ws);
        st->handleWinchStatus(ws.line_length, ws.speed, ws.tension, ws.status);
        break;
    }
    case MAVLINK_MSG_ID_NAMED_VALUE_FLOAT: {
        mavlink_named_value_float_t nv{};
        mavlink_msg_named_value_float_decode(&message, &nv);
        const qsizetype len = qstrnlen(nv.name, MAVLINK_MSG_NAMED_VALUE_FLOAT_FIELD_NAME_LEN);
        const QString name = QString::fromLatin1(nv.name, len);
        if (name.startsWith(QLatin1String("CG_"))) {
            st->handleNamedValue(name, nv.value);
        }
        break;
    }
    default:
        break;
    }
}
