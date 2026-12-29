#include "CargoManager.h"

#include "CargoComplexItem.h"
#include "CargoFleet.h"
#include "CargoLift.h"
#include "CargoPlanCreator.h"
#include "CargoVehicleStatus.h"
#include "Fact.h"
#include "ParameterManager.h"
#include "Vehicle.h"

#include <QtCore/QByteArray>
#include <QtCore/QSettings>

#include <cmath>
#include <limits>

namespace {
const QString kModeSetting = QStringLiteral("IteragriCargo/mode");
}

CargoManager::CargoManager(QObject *parent)
    : MissionModule(parent)
    , _fleet(new CargoFleet(this))
    , _lift(new CargoLift(_fleet, this))
{
    const int saved = QSettings().value(kModeSetting, _mode).toInt();
    if ((saved >= ModeManual) && (saved <= ModeWaypoint)) {
        _mode = saved;
    }
}

QObject *CargoManager::fleet() const
{
    return _fleet;
}

QObject *CargoManager::lift() const
{
    return _lift;
}

bool CargoManager::inLift(int vehicleId) const
{
    return _lift->involves(vehicleId);
}

void CargoManager::setMode(int mode)
{
    if ((mode < ModeManual) || (mode > ModeWaypoint) || (mode == _mode)) {
        return;
    }
    _mode = mode;
    QSettings().setValue(kModeSetting, mode);
    emit modeChanged();
    for (MissionVehicleStatus *st : statusList()) {
        emit st->statusChanged();   // "Mulai misi" is not offered in manual mode
    }
}

double CargoManager::vehicleParam(Vehicle *vehicle, const QString &name)
{
    if (!vehicle || vehicle->isOfflineEditingVehicle() || !vehicle->parameterManager()->parametersReady()
        || !vehicle->parameterManager()->parameterExists(ParameterManager::defaultComponentId, name)) {
        return std::numeric_limits<double>::quiet_NaN();
    }
    return vehicle->parameterManager()->getParameter(ParameterManager::defaultComponentId, name)->rawValue().toDouble();
}

double CargoManager::param(QObject *vehicle, const QString &name) const
{
    return vehicleParam(qobject_cast<Vehicle *>(vehicle), name);
}

bool CargoManager::setParam(QObject *vehicle, const QString &name, double value) const
{
    Vehicle *const v = qobject_cast<Vehicle *>(vehicle);
    if (std::isnan(vehicleParam(v, name))) {
        return false;
    }
    v->parameterManager()->getParameter(ParameterManager::defaultComponentId, name)->setRawValue(value);
    return true;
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
    return new CargoVehicleStatus(vehicle, this, this);
}

void CargoManager::handleMavlinkMessage(Vehicle *vehicle, const mavlink_message_t &message)
{
    if (!vehicle || (message.compid != vehicle->defaultComponentId())) {
        return;
    }
    if (message.msgid == MAVLINK_MSG_ID_TUNNEL) {
        _lift->relay(vehicle, message);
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
    case MAVLINK_MSG_ID_STATUSTEXT: {
        // ArduPilot reports the gripper only as text ("Gripper load grabbed / releasing / released")
        mavlink_statustext_t text{};
        mavlink_msg_statustext_decode(&message, &text);
        st->handleStatusText(QString::fromLatin1(text.text, qstrnlen(text.text, MAVLINK_MSG_STATUSTEXT_FIELD_TEXT_LEN)));
        break;
    }
    case MAVLINK_MSG_ID_NAMED_VALUE_FLOAT: {
        mavlink_named_value_float_t nv{};
        mavlink_msg_named_value_float_decode(&message, &nv);
        const qsizetype len = qstrnlen(nv.name, MAVLINK_MSG_NAMED_VALUE_FLOAT_FIELD_NAME_LEN);
        const QString name = QString::fromLatin1(nv.name, len);
        if (name.startsWith(QLatin1String("CG_"))) {
            st->handleNamedValue(name, nv.value);
        } else if (name.startsWith(QLatin1String("ML_"))) {
            _lift->handleNamedValue(vehicle, name, nv.value);
        }
        break;
    }
    default:
        break;
    }
}
