#include "CargoVehicleStatus.h"

#include "QGCLoggingCategory.h"
#include "Vehicle.h"

#include <cmath>

QGC_LOGGING_CATEGORY(CargoLog, "Custom.Cargo")

namespace {
constexpr const char *kModuleId     = "cargo";
constexpr double      kJogMeters    = 2.0;   // manual winch step
constexpr double      kJogRate      = 0.5;   // [m/s]
constexpr int         kGripperId    = 1;
constexpr int         kWinchId      = 1;
}

CargoVehicleStatus::CargoVehicleStatus(Vehicle *vehicle, QObject *parent)
    : MissionVehicleStatus(QLatin1String(kModuleId), vehicle, CargoProtocol::kTelemetryTimeoutMs, parent)
{
    (void) connect(this, &CargoVehicleStatus::valuesChanged, this, &MissionVehicleStatus::statusChanged);
}

QString CargoVehicleStatus::stateName(int state)
{
    switch (state) {
    case CargoProtocol::StateIdle:      return tr("Cargo siaga");
    case CargoProtocol::StateLoaded:    return tr("Muatan terpasang");
    case CargoProtocol::StateEnroute:   return tr("Menuju titik antar");
    case CargoProtocol::StateAtDrop:    return tr("Di titik antar");
    case CargoProtocol::StateLowering:  return tr("Menurunkan muatan");
    case CargoProtocol::StateReleased:  return tr("Muatan dilepas");
    case CargoProtocol::StateWinding:   return tr("Menggulung tali");
    case CargoProtocol::StateReturning: return tr("Kembali");
    case CargoProtocol::StateDone:      return tr("Antar selesai");
    case CargoProtocol::StateFault:     return tr("Gangguan cargo");
    default:                            return tr("Tidak diketahui");
    }
}

QString CargoVehicleStatus::winchStateText() const
{
    if (!_winchAvailable) {
        return tr("Tidak ada winch");
    }
    const unsigned int f = static_cast<unsigned int>(_winchFlags);
    if (!(f & MAV_WINCH_STATUS_HEALTHY))         return tr("Winch tidak sehat");
    if (f & MAV_WINCH_STATUS_ABANDON_LINE)       return tr("Tali dilepas habis");
    if (f & MAV_WINCH_STATUS_REDELIVER)          return tr("Antar ulang");
    if (f & MAV_WINCH_STATUS_RETRACTING)         return tr("Menggulung");
    if (f & MAV_WINCH_STATUS_DROPPING)           return tr("Menjatuhkan");
    if (f & MAV_WINCH_STATUS_ARRESTING)          return tr("Mengerem");
    if (f & MAV_WINCH_STATUS_MOVING) {
        return (_lineSpeed < 0.0) ? tr("Menggulung") : tr("Mengulur");
    }
    if (f & MAV_WINCH_STATUS_FULLY_RETRACTED)    return tr("Tergulung penuh");
    if (f & MAV_WINCH_STATUS_LOCKED)             return tr("Terkunci");
    return tr("Diam");
}

/*---------------------------------------------------------------------------*/
// MissionVehicleStatus

QString CargoVehicleStatus::stateText() const
{
    if (!telemetryAvailable()) {
        return tr("Cargo: menunggu data");
    }
    if (_scriptAvailable) {
        return stateName(_cargoState);
    }
    if (_winchAvailable && (static_cast<unsigned int>(_winchFlags) & MAV_WINCH_STATUS_MOVING)) {
        return tr("Winch: %1").arg(winchStateText());
    }
    if (_hookState == 1) {
        return stateName(CargoProtocol::StateLoaded);
    }
    return stateName(CargoProtocol::StateIdle);
}

int CargoVehicleStatus::stateKind() const
{
    if (!telemetryAvailable()) {
        return KindNeutral;
    }
    if (_winchAvailable && !(static_cast<unsigned int>(_winchFlags) & MAV_WINCH_STATUS_HEALTHY)) {
        return KindFault;
    }
    if (_scriptAvailable) {
        switch (_cargoState) {
        case CargoProtocol::StateEnroute:
        case CargoProtocol::StateLowering:
        case CargoProtocol::StateWinding:
        case CargoProtocol::StateReturning:
            return KindActive;
        case CargoProtocol::StateAtDrop:
            return KindWarning;
        case CargoProtocol::StateLoaded:
            return KindReady;
        case CargoProtocol::StateReleased:
        case CargoProtocol::StateDone:
            return KindDone;
        case CargoProtocol::StateFault:
            return KindFault;
        default:
            return KindNeutral;
        }
    }
    if (_winchAvailable && (static_cast<unsigned int>(_winchFlags) & MAV_WINCH_STATUS_MOVING)) {
        return KindActive;
    }
    return (_hookState == 1) ? KindReady : KindNeutral;
}

bool CargoVehicleStatus::needsAttention() const
{
    return stateKind() == KindFault;
}

QVariantList CargoVehicleStatus::cells() const
{
    const bool tlm = telemetryAvailable();
    QVariantList list;

    // Payload: load cell mass if the script sends it, else hook state
    if (tlm && (_payloadMass >= 0.0)) {
        list.append(makeCell(tr("Muatan"), num(_payloadMass, 2), QStringLiteral("kg"),
                             (_payloadMass > 0.05) ? LevelGood : LevelNormal));
    } else if (tlm && (_hookState >= 0)) {
        list.append(makeCell(tr("Muatan"), (_hookState == 1) ? tr("Terpasang") : tr("Kosong"), QString(),
                             (_hookState == 1) ? LevelGood : LevelNormal));
    } else {
        list.append(makeCell(tr("Muatan"), QStringLiteral("-"), QString()));
    }

    // Winch line and tension
    const bool winch = tlm && _winchAvailable;
    list.append(makeCell(tr("Tali winch"), (winch && std::isfinite(_lineLength)) ? num(_lineLength, 1) : QStringLiteral("-"),
                         QStringLiteral("m")));
    list.append(makeCell(tr("Tegangan"), (winch && std::isfinite(_tension)) ? num(_tension, 1) : QStringLiteral("-"),
                         QStringLiteral("kg")));
    int winchLevel = LevelNormal;
    if (winch) {
        const unsigned int f = static_cast<unsigned int>(_winchFlags);
        if (!(f & MAV_WINCH_STATUS_HEALTHY)) {
            winchLevel = LevelDanger;
        } else if (f & MAV_WINCH_STATUS_MOVING) {
            winchLevel = LevelWarning;
        } else {
            winchLevel = LevelGood;
        }
    }
    list.append(makeCell(tr("Winch"), winch ? winchStateText() : QStringLiteral("-"), QString(), winchLevel));
    return list;
}

QVariantList CargoVehicleStatus::actions() const
{
    const bool haveVehicle = vehicle() != nullptr;
    const bool winch = telemetryAvailable() && _winchAvailable;
    QVariantList list;
    list.append(makeAction(QStringLiteral("release"), tr("Lepas muatan"), QStringLiteral("/iteragri/icons/release.svg"),
                           haveVehicle, ConfirmHold,
                           tr("Gripper akan membuka dan muatan jatuh. Pastikan area di bawah drone aman."),
                           true /* tool strip */));
    list.append(makeAction(QStringLiteral("grab"), tr("Kunci gripper"), QStringLiteral("/iteragri/icons/grab.svg"),
                           haveVehicle, ConfirmNone));
    list.append(makeAction(QStringLiteral("winchDown"), tr("Ulur tali %1 m").arg(num(kJogMeters, 0)), QStringLiteral("/iteragri/icons/winch-down.svg"),
                           winch, ConfirmDialog, tr("Ulur tali winch %1 m?").arg(num(kJogMeters, 0))));
    list.append(makeAction(QStringLiteral("winchUp"), tr("Gulung tali %1 m").arg(num(kJogMeters, 0)), QStringLiteral("/iteragri/icons/winch-up.svg"),
                           winch, ConfirmNone));
    list.append(makeAction(QStringLiteral("winchStop"), tr("Stop winch"), QStringLiteral("/iteragri/icons/stop.svg"),
                           winch, ConfirmNone));
    return list;
}

bool CargoVehicleStatus::triggerAction(const QString &actionId)
{
    if (!actionEnabled(actionId)) {
        return false;
    }
    if (actionId == QLatin1String("release")) {
        releasePayload();
    } else if (actionId == QLatin1String("grab")) {
        grabPayload();
    } else if (actionId == QLatin1String("winchDown")) {
        winchRelative(kJogMeters, kJogRate);
    } else if (actionId == QLatin1String("winchUp")) {
        winchRelative(-kJogMeters, kJogRate);
    } else if (actionId == QLatin1String("winchStop")) {
        winchStop();
    } else {
        return false;
    }
    return true;
}

/*---------------------------------------------------------------------------*/
// Telemetry

void CargoVehicleStatus::handleWinchStatus(float lineLength, float speed, float tension, unsigned int flags)
{
    noteTelemetry();
    _winchAvailable = true;
    _lineLength = lineLength;
    _lineSpeed  = std::isfinite(speed) ? speed : 0.0;
    _tension    = tension;
    _winchFlags = static_cast<int>(flags);
    emit valuesChanged();
}

void CargoVehicleStatus::handleNamedValue(const QString &name, float value)
{
    using namespace CargoProtocol;

    noteTelemetry();
    if (name == QLatin1String(kNameState)) {
        const int st = static_cast<int>(std::lround(value));
        if ((st >= 0) && (st < StateCount)) {
            _scriptAvailable = true;
            _cargoState = st;
        }
    } else if (name == QLatin1String(kNameMass)) {
        _payloadMass = value;
    } else if (name == QLatin1String(kNameHook)) {
        _hookState = (value > 0.5f) ? 1 : 0;
    }
    emit valuesChanged();
}

/*---------------------------------------------------------------------------*/
// Commands

void CargoVehicleStatus::releasePayload()
{
    qCDebug(CargoLog) << "vehicle" << vehicleId() << "release payload";
    sendCommand(MAV_CMD_DO_GRIPPER, static_cast<float>(kGripperId), static_cast<float>(GRIPPER_ACTION_RELEASE));
}

void CargoVehicleStatus::grabPayload()
{
    qCDebug(CargoLog) << "vehicle" << vehicleId() << "grab payload";
    sendCommand(MAV_CMD_DO_GRIPPER, static_cast<float>(kGripperId), static_cast<float>(GRIPPER_ACTION_GRAB));
}

void CargoVehicleStatus::winchRelative(double meters, double rate)
{
    qCDebug(CargoLog) << "vehicle" << vehicleId() << "winch relative" << meters << rate;
    sendCommand(MAV_CMD_DO_WINCH, static_cast<float>(kWinchId), static_cast<float>(WINCH_RELATIVE_LENGTH_CONTROL),
                static_cast<float>(meters), static_cast<float>(std::fabs(rate)));
}

void CargoVehicleStatus::winchStop()
{
    qCDebug(CargoLog) << "vehicle" << vehicleId() << "winch stop";
    sendCommand(MAV_CMD_DO_WINCH, static_cast<float>(kWinchId), static_cast<float>(WINCH_RATE_CONTROL), 0.0f, 0.0f);
}
