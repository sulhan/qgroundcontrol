#include "AgriVehicleStatus.h"

#include "QGCLoggingCategory.h"
#include "QGCMAVLink.h"
#include "Vehicle.h"

#include <cmath>

QGC_LOGGING_CATEGORY(AgriLog, "Custom.Agri")

AgriVehicleStatus::AgriVehicleStatus(Vehicle *vehicle, QObject *parent)
    : QObject(parent)
    , _vehicle(vehicle)
    , _vehicleId(vehicle ? vehicle->id() : 0)
{
    _timeoutTimer.setInterval(1000);
    _timeoutTimer.setSingleShot(false);
    (void) connect(&_timeoutTimer, &QTimer::timeout, this, &AgriVehicleStatus::_checkTimeout);
    _timeoutTimer.start();
}

Vehicle *AgriVehicleStatus::vehicle() const
{
    return _vehicle.data();
}

QObject *AgriVehicleStatus::vehicleObject() const
{
    return _vehicle.data();
}

double AgriVehicleStatus::tankPercent() const
{
    if (_tankCapacity <= 0.0) {
        return -1.0;
    }
    return qBound(0.0, (_tankLiters / _tankCapacity) * 100.0, 100.0);
}

bool AgriVehicleStatus::needsAttention() const
{
    return (_state == TankEmpty) || (_state == LandedWait) || (_state == Ready) || (_state == Fault) || (_state == Paused);
}

QString AgriVehicleStatus::stateName(int state)
{
    switch (state) {
    case Idle:       return tr("Siaga");
    case Spraying:   return tr("Menyemprot");
    case Paused:     return tr("Berhenti (hold)");
    case TankEmpty:  return tr("Tangki habis");
    case Returning:  return tr("Kembali refill");
    case LandedWait: return tr("Menunggu refill");
    case Ready:      return tr("Siap lanjut");
    case Resuming:   return tr("Menuju titik henti");
    case Done:       return tr("Selesai");
    case Fault:      return tr("Gangguan sensor");
    default:         return tr("Tidak diketahui");
    }
}

void AgriVehicleStatus::handleNamedValue(const QString &name, float value)
{
    using namespace AgriProtocol;

    _lastRx.restart();
    if (!_telemetryAvailable) {
        _telemetryAvailable = true;
        emit telemetryAvailableChanged(true);
        emit stateChanged();   // canResume depends on telemetryAvailable
    }

    if (name == QLatin1String(kNameState)) {
        _setState(static_cast<int>(std::lround(value)));
    } else if (name == QLatin1String(kNameTank)) {
        _tankLiters = value;
        emit valuesChanged();
    } else if (name == QLatin1String(kNameTankCap)) {
        _tankCapacity = value;
        emit valuesChanged();
    } else if (name == QLatin1String(kNameFlow)) {
        _flowLpm = value;
        emit valuesChanged();
    } else if (name == QLatin1String(kNameFloat)) {
        _floatKnown = true;
        _floatHasLiquid = value > 0.5f;
        emit valuesChanged();
    } else if (name == QLatin1String(kNameObstacle)) {
        _obstacleDistance = value;
        emit valuesChanged();
    } else if (name == QLatin1String(kNameArea)) {
        _areaHa = value;
        emit valuesChanged();
    } else if (name == QLatin1String(kNameBreakWp)) {
        const int wp = static_cast<int>(std::lround(value));
        if (wp != _breakpointWp) {
            _breakpointWp = wp;
            if (wp < 0) {
                _breakpointCoord = QGeoCoordinate();
            }
            emit breakpointChanged();
        }
    }
}

void AgriVehicleStatus::_setState(int state)
{
    if ((state < 0) || (state >= AgriProtocol::StateCount) || (state == _state)) {
        return;
    }
    const int previous = _state;
    _state = state;

    // The FC owns the real breakpoint. We remember where the vehicle was when spraying
    // stopped so the operator can see it on the map (GLOBAL_POSITION_INT precision).
    const bool wasSpraying = (previous == Spraying) || (previous == Paused);
    if (wasSpraying && ((state == TankEmpty) || (state == Returning)) && _vehicle) {
        _breakpointCoord = _vehicle->coordinate();
        emit breakpointChanged();
    }
    if ((state == Spraying) && (previous == Resuming)) {
        _breakpointCoord = QGeoCoordinate();
        emit breakpointChanged();
    }

    qCDebug(AgriLog) << "vehicle" << _vehicleId << "state" << stateName(previous) << "->" << stateName(state);
    emit stateChanged();
}

void AgriVehicleStatus::_checkTimeout()
{
    if (_telemetryAvailable && (!_lastRx.isValid() || (_lastRx.elapsed() > AgriProtocol::kTelemetryTimeoutMs))) {
        _telemetryAvailable = false;
        emit telemetryAvailableChanged(false);
        emit stateChanged();
    }
}

void AgriVehicleStatus::_sendAction(AgriProtocol::Action action)
{
    Vehicle *const vehicle = _vehicle.data();
    if (!vehicle) {
        qCWarning(AgriLog) << "send action without vehicle" << action;
        return;
    }
    qCDebug(AgriLog) << "vehicle" << _vehicleId << "action" << action;
    vehicle->sendMavCommand(vehicle->defaultComponentId(),
                            MAV_CMD_USER_1,
                            true /* showError */,
                            static_cast<float>(action));
}

void AgriVehicleStatus::resume()          { _sendAction(AgriProtocol::ActionResume); }
void AgriVehicleStatus::pause()           { _sendAction(AgriProtocol::ActionPause); }
void AgriVehicleStatus::returnToRefill()  { _sendAction(AgriProtocol::ActionReturnRefill); }
void AgriVehicleStatus::clearBreakpoint() { _sendAction(AgriProtocol::ActionClearBreakpoint); }
