#include "CargoVehicleStatus.h"

#include "CargoManager.h"
#include "CustomPlugin.h"
#include "LinkInterface.h"
#include "MAVLinkProtocol.h"
#include "MissionManager.h"
#include "ProfileManager.h"
#include "QGCLoggingCategory.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"

#include <QtCore/QTimer>

#include <cmath>

QGC_LOGGING_CATEGORY(CargoLog, "Custom.Cargo")

namespace {
constexpr const char *kModuleId     = "cargo";
constexpr double      kJogMeters    = 2.0;   // manual winch step
constexpr double      kJogRate      = 0.5;   // [m/s]; ArduPilot uses WINCH_RATE_MAX
constexpr double      kHoldMeters   = 1.0;   // line per winchJog call
constexpr int         kGripperId    = 1;
constexpr int         kWinchId      = 1;

bool cargoProfileSelected()
{
    const CustomPlugin *const plugin = qobject_cast<CustomPlugin *>(CustomPlugin::instance());
    const ProfileManager *const profiles = plugin ? qobject_cast<ProfileManager *>(plugin->profiles()) : nullptr;
    return profiles && (profiles->selectedProfile() == QLatin1String(kModuleId));
}
}

CargoVehicleStatus::CargoVehicleStatus(Vehicle *vehicle, const CargoManager *manager, QObject *parent)
    : MissionVehicleStatus(QLatin1String(kModuleId), vehicle, CargoProtocol::kTelemetryTimeoutMs, parent)
    , _manager(manager)
{
    (void) connect(this, &CargoVehicleStatus::valuesChanged, this, &MissionVehicleStatus::statusChanged);
    if (vehicle) {
        (void) connect(vehicle, &Vehicle::armedChanged, this, &CargoVehicleStatus::_armedChanged);
        (void) connect(vehicle, &Vehicle::flyingChanged, this, &CargoVehicleStatus::valuesChanged);
        (void) connect(vehicle, &Vehicle::flightModeChanged, this, &CargoVehicleStatus::valuesChanged);
        if (MissionManager *const mm = vehicle->missionManager()) {
            (void) connect(mm, &PlanManager::newMissionItemsAvailable, this, &CargoVehicleStatus::_missionChanged);
            (void) connect(mm, &PlanManager::sendComplete, this, &CargoVehicleStatus::_missionChanged);
            (void) connect(mm, &PlanManager::currentIndexChanged, this, &CargoVehicleStatus::_missionChanged);
        }
    }
}

/*---------------------------------------------------------------------------*/
// Mission on the drone

void CargoVehicleStatus::_missionChanged()
{
    Vehicle *const v = vehicle();
    if (!v || !v->missionManager()) {
        return;
    }
    _items.clear();
    for (const MissionItem *item : v->missionManager()->missionItems()) {
        _items.push_back({ static_cast<int>(item->command()), item->param2(), item->param3() });
    }
    _progress = cargo::progressAt(_items, v->missionManager()->currentIndex());

    // NAV_LAND as the last step: the FC disarms there and runs nothing after it, so the app opens
    // the gripper once the drone is on the ground (_armedChanged). On disarm MISSION_CURRENT jumps
    // back to item 1 (seen in SITL), possibly before the disarm is known: that does not count.
    const int index = v->missionManager()->currentIndex();
    if (_missionActive() && (_progress.stage == cargo::Stage::Landing) && (_progress.total > 0)) {
        _deliverOnLanding = true;
    } else if (index > 1) {
        _deliverOnLanding = false;
    }
    emit valuesChanged();
}

bool CargoVehicleStatus::_missionActive() const
{
    const Vehicle *const v = vehicle();
    return v && v->armed() && (v->flightMode() == v->missionFlightMode());
}

void CargoVehicleStatus::_armedChanged(bool armed)
{
    const Vehicle *const v = vehicle();
    // only when the mission itself landed the drone, and only on the cargo page (another mission
    // type may also end with a landing)
    if (!armed && _deliverOnLanding && v && (v->flightMode() == v->missionFlightMode()) && cargoProfileSelected()) {
        qCDebug(CargoLog) << "vehicle" << vehicleId() << "landed at the drop point, release";
        releasePayload();
    }
    _deliverOnLanding = false;
    emit valuesChanged();
}

QString CargoVehicleStatus::_stageText() const
{
    switch (_progress.stage) {
    case cargo::Stage::Takeoff:   return tr("Lepas landas");
    case cargo::Stage::Gathering: return tr("Menunggu formasi");
    case cargo::Stage::Enroute:   return (_progress.total > 0) ? tr("Menuju titik antar") : tr("Menuju titik");
    case cargo::Stage::Placing:   return tr("Turun untuk lepas");
    case cargo::Stage::Lowering:  return tr("Mengulur tali");
    case cargo::Stage::Released:  return tr("Muatan dilepas");
    case cargo::Stage::Winding:   return tr("Menggulung tali");
    case cargo::Stage::Landing:   return tr("Mendarat di titik antar");
    case cargo::Stage::Returning: return tr("Kembali ke A");
    case cargo::Stage::Idle:      break;
    }
    return tr("Cargo siaga");
}

double CargoVehicleStatus::progress() const
{
    return (_progress.total > 0) ? (static_cast<double>(_progress.delivered) / _progress.total) : -1.0;
}

bool CargoVehicleStatus::missionStartAllowed() const
{
    return !_manager || ((_manager->mode() != CargoManager::ModeManual) && !_manager->inLift(vehicleId()));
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
    if (_scriptAvailable && telemetryAvailable()) {
        return stateName(_cargoState);
    }
    if (_missionActive()) {
        return _stageText();
    }
    if (_winchAvailable && (static_cast<unsigned int>(_winchFlags) & MAV_WINCH_STATUS_MOVING)) {
        return tr("Winch: %1").arg(winchStateText());
    }
    if ((_hookState == 1) || (_gripperState == 1)) {
        return tr("Muatan terkunci");
    }
    return stateName(CargoProtocol::StateIdle);
}

int CargoVehicleStatus::stateKind() const
{
    if (_missionActive() && !(_scriptAvailable && telemetryAvailable())) {
        if (_winchAvailable && telemetryAvailable() && !(static_cast<unsigned int>(_winchFlags) & MAV_WINCH_STATUS_HEALTHY)) {
            return KindFault;
        }
        return (_progress.stage == cargo::Stage::Gathering) ? KindReady : KindActive;
    }
    if (!telemetryAvailable()) {
        return (_gripperState == 1) ? KindReady : KindNeutral;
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
    return ((_hookState == 1) || (_gripperState == 1)) ? KindReady : KindNeutral;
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
        QString text = QStringLiteral("-");
        int level = LevelNormal;
        switch (_gripperState) {
        case 0: text = tr("Terbuka");  break;
        case 1: text = tr("Terkunci"); level = LevelGood;    break;
        case 2: text = tr("Bergerak"); level = LevelWarning; break;
        default:                                             break;
        }
        list.append(makeCell(tr("Muatan"), text, QString(), level));
    }

    // Deliveries of the mission on the drone
    list.append(makeCell(tr("Antar"), (_progress.total > 0) ? QStringLiteral("%1 / %2").arg(_progress.delivered).arg(_progress.total) : QStringLiteral("-"),
                         QString(), ((_progress.total > 0) && (_progress.delivered >= _progress.total)) ? LevelGood : LevelNormal, progress()));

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
    Vehicle *const v = vehicle();
    const double height = v ? v->altitudeRelative()->rawValue().toDouble() : 0.0;
    const QString effect = (v && v->flying() && std::isfinite(height))
        ? tr("Gripper membuka SEKARANG, tinggi %1 m di atas A. Pastikan area di bawah kosong.").arg(num(height, 1))
        : tr("Gripper membuka");
    QVariantList list;
    list.append(makeAction(QStringLiteral("release"), tr("Lepas muatan"), QStringLiteral("/iteragri/icons/release.svg"),
                           haveVehicle, ConfirmHold, effect, true /* tool strip */));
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

void CargoVehicleStatus::handleStatusText(const QString &text)
{
    int state = _gripperState;
    if (text.startsWith(QLatin1String("Gripper load released"))) {
        state = 0;
    } else if (text.startsWith(QLatin1String("Gripper load grabbed"))) {
        state = 1;
    } else if (text.startsWith(QLatin1String("Gripper load releasing")) || text.startsWith(QLatin1String("Gripper load grabbing"))) {
        state = 2;
    }
    if (state != _gripperState) {
        _gripperState = state;
        emit valuesChanged();
    }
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
    ++_winchSerial;
    sendCommand(MAV_CMD_DO_WINCH, static_cast<float>(kWinchId), static_cast<float>(WINCH_RELATIVE_LENGTH_CONTROL),
                static_cast<float>(meters), static_cast<float>(std::fabs(rate)));
}

/// Straight to the link: QGC's command queue refuses a DO_WINCH while the previous one waits for its
/// answer, and a stop must never be refused.
void CargoVehicleStatus::_sendWinchNow(int action, float length, float rate)
{
    Vehicle *const v = vehicle();
    if (!v) {
        return;
    }
    const SharedLinkInterfacePtr link = v->vehicleLinkManager()->primaryLink().lock();
    if (!link) {
        return;
    }
    mavlink_message_t msg{};
    (void) mavlink_msg_command_long_pack_chan(
        static_cast<uint8_t>(MAVLinkProtocol::instance()->getSystemId()),
        static_cast<uint8_t>(MAVLinkProtocol::getComponentId()),
        link->mavlinkChannel(), &msg,
        static_cast<uint8_t>(v->id()), static_cast<uint8_t>(v->defaultComponentId()),
        MAV_CMD_DO_WINCH, 0 /* confirmation */,
        static_cast<float>(kWinchId), static_cast<float>(action), length, rate, 0.0f, 0.0f, 0.0f);
    (void) v->sendMessageOnLinkThreadSafe(link.get(), msg);
}

void CargoVehicleStatus::winchStop()
{
    qCDebug(CargoLog) << "vehicle" << vehicleId() << "winch stop";
    // sent three times, a lost packet must not keep the line running
    const int serial = ++_winchSerial;
    for (const int delayMs : { 0, 200, 600 }) {
        QTimer::singleShot(delayMs, this, [this, serial]() {
            if (serial == _winchSerial) {
                _sendWinchNow(WINCH_RATE_CONTROL, 0.0f, 0.0f);
            }
        });
    }
}

void CargoVehicleStatus::winchJog(bool down)
{
    ++_winchSerial;   // drop repeats of an earlier stop
    _sendWinchNow(WINCH_RELATIVE_LENGTH_CONTROL, static_cast<float>(down ? kHoldMeters : -kHoldMeters), static_cast<float>(kJogRate));
}
