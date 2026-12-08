#include "MissionVehicleStatus.h"

#include "QGCLoggingCategory.h"
#include "Vehicle.h"

#include <cmath>

QGC_LOGGING_CATEGORY(MissionStatusLog, "Custom.Core.MissionStatus")

MissionVehicleStatus::MissionVehicleStatus(const QString &moduleId, Vehicle *vehicle, int telemetryTimeoutMs, QObject *parent)
    : QObject(parent)
    , _moduleId(moduleId)
    , _vehicle(vehicle)
    , _vehicleId(vehicle ? vehicle->id() : 0)
    , _timeoutMs(telemetryTimeoutMs)
{
    _timeoutTimer.setInterval(1000);
    _timeoutTimer.setSingleShot(false);
    (void) connect(&_timeoutTimer, &QTimer::timeout, this, &MissionVehicleStatus::_checkTimeout);
    _timeoutTimer.start();
}

MissionVehicleStatus::~MissionVehicleStatus() = default;

Vehicle *MissionVehicleStatus::vehicle() const
{
    return _vehicle.data();
}

QObject *MissionVehicleStatus::vehicleObject() const
{
    return _vehicle.data();
}

bool MissionVehicleStatus::triggerAction(const QString &actionId)
{
    qCDebug(MissionStatusLog) << _moduleId << "unhandled action" << actionId;
    return false;
}

bool MissionVehicleStatus::actionEnabled(const QString &actionId) const
{
    const QVariantList list = actions();
    for (const QVariant &v : list) {
        const QVariantMap action = v.toMap();
        if (action.value(QStringLiteral("id")).toString() == actionId) {
            return action.value(QStringLiteral("enabled")).toBool();
        }
    }
    return false;
}

QVariantMap MissionVehicleStatus::makeCell(const QString &label, const QString &value, const QString &unit, int level, double meter)
{
    QVariantMap cell;
    cell[QStringLiteral("label")] = label;
    cell[QStringLiteral("value")] = value;
    cell[QStringLiteral("unit")]  = unit;
    cell[QStringLiteral("level")] = level;
    cell[QStringLiteral("meter")] = meter;
    return cell;
}

QVariantMap MissionVehicleStatus::makeAction(const QString &id, const QString &text, const QString &icon, bool enabled,
                                             int confirm, const QString &confirmText, bool toolStrip)
{
    QVariantMap action;
    action[QStringLiteral("id")]          = id;
    action[QStringLiteral("text")]        = text;
    action[QStringLiteral("icon")]        = icon;
    action[QStringLiteral("enabled")]     = enabled;
    action[QStringLiteral("confirm")]     = confirm;
    action[QStringLiteral("confirmText")] = confirmText;
    action[QStringLiteral("toolStrip")]   = toolStrip;
    return action;
}

QString MissionVehicleStatus::num(double value, int decimals)
{
    if (!std::isfinite(value)) {
        return QStringLiteral("-");
    }
    return QString::number(value, 'f', decimals).replace(QLatin1Char('.'), QLatin1Char(','));
}

void MissionVehicleStatus::noteTelemetry()
{
    _lastRx.restart();
    if (!_telemetryAvailable) {
        _telemetryAvailable = true;
        emit telemetryAvailableChanged(true);
        emit statusChanged();
    }
}

void MissionVehicleStatus::_checkTimeout()
{
    if (_telemetryAvailable && (!_lastRx.isValid() || (_lastRx.elapsed() > _timeoutMs))) {
        _telemetryAvailable = false;
        emit telemetryAvailableChanged(false);
        emit statusChanged();
    }
}

void MissionVehicleStatus::sendCommand(MAV_CMD command, float param1, float param2, float param3,
                                       float param4, float param5, float param6, float param7)
{
    Vehicle *const vehicle = _vehicle.data();
    if (!vehicle) {
        qCWarning(MissionStatusLog) << _moduleId << "command without vehicle" << command;
        return;
    }
    qCDebug(MissionStatusLog) << _moduleId << "vehicle" << _vehicleId << "command" << command << param1 << param2 << param3 << param4;
    vehicle->sendMavCommand(vehicle->defaultComponentId(), command, true /* showError */,
                            param1, param2, param3, param4, param5, param6, param7);
}
