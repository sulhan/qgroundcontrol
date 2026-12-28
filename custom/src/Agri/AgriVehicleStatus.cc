#include "AgriVehicleStatus.h"

#include <QtCore/QTime>

#include "QGCLoggingCategory.h"
#include "Fact.h"
#include "FactGroup.h"
#include "QGCMAVLink.h"
#include "Vehicle.h"

#include <cmath>

QGC_LOGGING_CATEGORY(AgriLog, "Custom.Agri")

namespace {
constexpr const char *kModuleId = "agri";
}

AgriVehicleStatus::AgriVehicleStatus(Vehicle *vehicle, QObject *parent)
    : MissionVehicleStatus(QLatin1String(kModuleId), vehicle, AgriProtocol::kTelemetryTimeoutMs, parent)
{
    // canResume and the generic status depend on the telemetry flag too
    (void) connect(this, &MissionVehicleStatus::telemetryAvailableChanged, this, &AgriVehicleStatus::stateChanged);
    (void) connect(this, &AgriVehicleStatus::stateChanged,      this, &MissionVehicleStatus::statusChanged);
    (void) connect(this, &AgriVehicleStatus::valuesChanged,     this, &MissionVehicleStatus::statusChanged);
    (void) connect(this, &AgriVehicleStatus::breakpointChanged, this, &MissionVehicleStatus::statusChanged);

    // Radars without the script: ArduPilot's DISTANCE_SENSOR (orientation PITCH_270 downward,
    // NONE forward: rangefinder or the proximity sector ahead)
    if (vehicle && vehicle->distanceSensorFactGroup()) {
        for (const QString &name : { QStringLiteral("rotationPitch270"), QStringLiteral("rotationNone") }) {
            Fact *const fact = vehicle->distanceSensorFactGroup()->getFact(name);
            if (fact) {
                (void) connect(fact, &Fact::rawValueChanged, this, [this]() {
                    if (!telemetryAvailable()) {
                        emit valuesChanged();
                    }
                });
            }
        }
    }
}

void AgriVehicleStatus::setPlannedArea(double ha)
{
    const double v = (std::isfinite(ha) && (ha > 0.0)) ? ha : -1.0;
    if (std::fabs(v - _plannedAreaHa) > 1e-6) {
        _plannedAreaHa = v;
        emit valuesChanged();
    }
}

double AgriVehicleStatus::groundDistance() const
{
    if (telemetryAvailable()) {
        return _groundDistance;
    }
    Vehicle *const v = vehicle();
    if (v && v->distanceSensorFactGroup()) {
        const Fact *const down = v->distanceSensorFactGroup()->getFact(QStringLiteral("rotationPitch270"));
        bool ok = false;
        const double m = down ? down->rawValue().toDouble(&ok) : 0.0;
        if (ok && std::isfinite(m) && (m > 0.0)) {
            return m;
        }
    }
    return -1.0;
}

double AgriVehicleStatus::obstacleDistance() const
{
    if (telemetryAvailable()) {
        return _obstacleDistance;
    }
    Vehicle *const v = vehicle();
    if (v && v->distanceSensorFactGroup()) {
        const Fact *const ahead = v->distanceSensorFactGroup()->getFact(QStringLiteral("rotationNone"));
        bool ok = false;
        const double m = ahead ? ahead->rawValue().toDouble(&ok) : 0.0;
        if (ok && std::isfinite(m) && (m > 0.0)) {
            return m;
        }
    }
    return -1.0;
}

double AgriVehicleStatus::tankPercent() const
{
    if (_tankCapacity <= 0.0) {
        return -1.0;
    }
    return qBound(0.0, (_tankLiters / _tankCapacity) * 100.0, 100.0);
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

/*---------------------------------------------------------------------------*/
// MissionVehicleStatus

QString AgriVehicleStatus::stateText() const
{
    return telemetryAvailable() ? stateName(_state) : tr("Menunggu data agri");
}

int AgriVehicleStatus::stateKind() const
{
    if (!telemetryAvailable()) {
        return KindNeutral;
    }
    switch (_state) {
    case Spraying:
    case Resuming:
        return KindActive;
    case Paused:
    case TankEmpty:
    case Returning:
    case LandedWait:
        return KindWarning;
    case Ready:
        return KindReady;
    case Fault:
        return KindFault;
    case Done:
        return KindDone;
    default:
        return KindNeutral;
    }
}

bool AgriVehicleStatus::needsAttention() const
{
    if (!telemetryAvailable()) {
        return false;
    }
    return (_state == TankEmpty) || (_state == LandedWait) || (_state == Ready) || (_state == Fault) || (_state == Paused);
}

QString AgriVehicleStatus::progressText() const
{
    if (!telemetryAvailable()) {
        return QString();
    }
    return (_plannedAreaHa > 0.0) ? tr("%1 / %2 ha").arg(num(_areaHa, 2), num(_plannedAreaHa, 2))
                                  : tr("%1 ha").arg(num(_areaHa, 2));
}

QVariantList AgriVehicleStatus::cells() const
{
    const bool tlm = telemetryAvailable();
    QVariantList list;

    // Tank
    const double pct = tankPercent();
    int tankLevel = LevelNormal;
    if (tlm && (pct >= 0.0)) {
        tankLevel = (pct < 15.0) ? LevelDanger : ((pct < 35.0) ? LevelWarning : LevelGood);
    }
    list.append(makeCell(tr("Tangki"),
                         tlm ? num(_tankLiters, 1) : QStringLiteral("-"),
                         (_tankCapacity > 0.0) ? tr("/ %1 L").arg(num(_tankCapacity, 0)) : QStringLiteral("L"),
                         tankLevel,
                         (tlm && (pct >= 0.0)) ? pct / 100.0 : -1.0));

    // Flow
    list.append(makeCell(tr("Debit"), tlm ? num(_flowLpm, 1) : QStringLiteral("-"), tr("L/mnt")));

    // Area sprayed / area of the plan on the drone (like the tank: value, "/ total", bar)
    if (_plannedAreaHa > 0.0) {
        const double done = tlm ? qBound(0.0, _areaHa / _plannedAreaHa, 1.0) : -1.0;
        list.append(makeCell(tr("Luas"), tlm ? num(_areaHa, 2) : QStringLiteral("-"),
                             tr("/ %1 ha").arg(num(_plannedAreaHa, 2)),
                             (tlm && (done >= 0.999)) ? LevelGood : LevelNormal, done));
    } else {
        list.append(makeCell(tr("Luas"), tlm ? num(_areaHa, 2) : QStringLiteral("-"), tr("ha")));
    }

    // Float switch
    QString floatText = QStringLiteral("-");
    int floatLevel = LevelNormal;
    if (tlm && _floatKnown) {
        floatText  = _floatHasLiquid ? tr("Ada") : tr("Kosong");
        floatLevel = _floatHasLiquid ? LevelGood : LevelDanger;
    }
    list.append(makeCell(tr("Pelampung"), floatText, QString(), floatLevel));

    // Obstacle radar
    QString obstText = QStringLiteral("-");
    QString obstUnit;
    int obstLevel = LevelNormal;
    const double obst = obstacleDistance();   // also without the script, from DISTANCE_SENSOR
    if (tlm || (obst >= 0.0)) {
        if (obst < 0.0) {
            obstText  = tr("Aman");
            obstLevel = LevelGood;
        } else {
            obstText  = num(obst, 1);
            obstUnit  = QStringLiteral("m");
            obstLevel = (obst < 5.0) ? LevelDanger : ((obst < 10.0) ? LevelWarning : LevelNormal);
        }
    }
    list.append(makeCell(tr("Rintangan"), obstText, obstUnit, obstLevel));

    // Downward radar: height above the crop / ground (also without the script, from DISTANCE_SENSOR)
    const double ground = groundDistance();
    QString groundText = QStringLiteral("-");
    QString groundUnit;
    int groundLevel = LevelNormal;
    if (ground >= 0.0) {
        groundText = num(ground, 1);
        groundUnit = QStringLiteral("m");
        const Vehicle *const v = vehicle();
        if (v && v->flying()) {
            groundLevel = (ground < 1.0) ? LevelDanger : ((ground < 2.0) ? LevelWarning : LevelNormal);
        }
    } else if (tlm) {
        groundText = tr("Tidak ada");
    }
    if (tlm && (_radarLift > 0.05)) {
        // radar guard of the FC script lifts the route ("Ikuti track"): show by how much
        groundUnit = tr("m, naik %1").arg(num(_radarLift, 1));
        groundLevel = qMax(groundLevel, static_cast<int>(LevelWarning));
    }
    list.append(makeCell(tr("Radar bawah"), groundText, groundUnit, groundLevel));

    // Breakpoint: always listed so the strip layout does not jump
    if (tlm && hasBreakpoint()) {
        list.append(makeCell(tr("Titik henti"), tr("WP %1").arg(_breakpointWp), QString(), LevelWarning));
    } else {
        list.append(makeCell(tr("Titik henti"), tlm ? tr("Tidak ada") : QStringLiteral("-"), QString()));
    }
    return list;
}

bool AgriVehicleStatus::_canPause() const
{
    return telemetryAvailable() && ((_state == Spraying) || (_state == Resuming));
}

bool AgriVehicleStatus::_canRefill() const
{
    return telemetryAvailable() && ((_state == Spraying) || (_state == Paused));
}

bool AgriVehicleStatus::_canClearBreakpoint() const
{
    return telemetryAvailable() && hasBreakpoint()
           && ((_state == Idle) || (_state == LandedWait) || (_state == Ready) || (_state == Done));
}

QVariantList AgriVehicleStatus::actions() const
{
    QVariantList list;
    list.append(makeAction(QStringLiteral("resume"), tr("Lanjut semprot"), QStringLiteral("/iteragri/icons/play.svg"),
                           canResume(), ConfirmHold,
                           tr("Drone akan lepas landas dan terbang ke titik henti, lalu lanjut menyemprot.")));
    list.append(makeAction(QStringLiteral("pause"), tr("Jeda"), QStringLiteral("/iteragri/icons/pause.svg"),
                           _canPause(), ConfirmNone));
    list.append(makeAction(QStringLiteral("refill"), tr("Refill sekarang"), QStringLiteral("/iteragri/icons/refill.svg"),
                           _canRefill(), ConfirmDialog,
                           tr("Simpan titik henti sekarang dan pulang ke titik refill?"),
                           true /* tool strip */));
    list.append(makeAction(QStringLiteral("clearBreakpoint"), tr("Hapus titik henti"), QStringLiteral("/iteragri/icons/trash.svg"),
                           _canClearBreakpoint(), ConfirmDialog,
                           tr("Titik henti dihapus. Misi berikutnya mulai dari awal. Lanjutkan?")));
    return list;
}

QString AgriVehicleStatus::primaryActionId() const
{
    if (canResume()) {
        return QStringLiteral("resume");
    }
    if (_canPause()) {
        return QStringLiteral("pause");
    }
    return QString();
}

bool AgriVehicleStatus::missionStartAllowed() const
{
    // Without the script (no telemetry) nothing blocks the standard start
    return !telemetryAvailable() || ((_state == Idle) && !hasBreakpoint());
}

QString AgriVehicleStatus::waitText() const
{
    if (!telemetryAvailable()) {
        return QString();
    }
    switch (_state) {
    case LandedWait:
        return tr("Menunggu isi ulang tangki");
    case Done:
        return tr("Misi selesai");
    default:
        return hasBreakpoint() && (_state == Idle) ? tr("Titik henti tersimpan") : QString();
    }
}

void AgriVehicleStatus::planReplaced()
{
    // The breakpoint marker belongs to the old plan
    if (_breakpointCoord.isValid()) {
        _breakpointCoord = QGeoCoordinate();
        emit breakpointChanged();
    }
    // FC (script v1.3+): CLEAR_BREAKPOINT = breakpoint gone, state Siaga, mission from its first
    // item. Only with a live script: without one nobody would answer the command.
    if (telemetryAvailable()) {
        qCDebug(AgriLog) << "vehicle" << vehicleId() << "new plan uploaded: start over";
        clearBreakpoint();
    }
}

bool AgriVehicleStatus::triggerAction(const QString &actionId)
{
    if ((actionId == QLatin1String("resume")) && canResume()) {
        resume();
    } else if ((actionId == QLatin1String("pause")) && _canPause()) {
        pause();
    } else if ((actionId == QLatin1String("refill")) && _canRefill()) {
        returnToRefill();
    } else if ((actionId == QLatin1String("clearBreakpoint")) && _canClearBreakpoint()) {
        clearBreakpoint();
    } else {
        return false;
    }
    return true;
}

/*---------------------------------------------------------------------------*/
// Telemetry

void AgriVehicleStatus::handleNamedValue(const QString &name, float value)
{
    using namespace AgriProtocol;

    noteTelemetry();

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
    } else if (name == QLatin1String(kNameGround)) {
        _groundDistance = value;
        emit valuesChanged();
    } else if (name == QLatin1String(kNameRadarLift)) {
        if (std::fabs(value - _radarLift) > 0.01) {
            _radarLift = value;
            emit valuesChanged();
        }
    } else if (name == QLatin1String(kNameFloatRaw)) {
        _floatRaw = value;
        emit valuesChanged();
    } else if (name == QLatin1String(kNameVolume)) {
        _volumeLiters = value;
        emit valuesChanged();
    } else if (name == QLatin1String(kNamePump)) {
        if (std::fabs(value - _pumpSeconds) > 0.01) {
            _pumpSeconds = value;
            emit valuesChanged();
        }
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
    Vehicle *const v = vehicle();
    const bool wasSpraying = (previous == Spraying) || (previous == Paused);
    if (wasSpraying && ((state == TankEmpty) || (state == Returning)) && v) {
        _breakpointCoord = v->coordinate();
        emit breakpointChanged();
    }
    if ((state == Spraying) && (previous == Resuming)) {
        _breakpointCoord = QGeoCoordinate();
        emit breakpointChanged();
    }

    qCDebug(AgriLog) << "vehicle" << vehicleId() << "state" << stateName(previous) << "->" << stateName(state);
    emit stateChanged();
}

void AgriVehicleStatus::_sendAction(AgriProtocol::Action action)
{
    qCDebug(AgriLog) << "vehicle" << vehicleId() << "action" << action;
    sendCommand(MAV_CMD_USER_1, static_cast<float>(action));
}

void AgriVehicleStatus::resume()          { _sendAction(AgriProtocol::ActionResume); }
void AgriVehicleStatus::pause()           { _sendAction(AgriProtocol::ActionPause); }
void AgriVehicleStatus::returnToRefill()  { _sendAction(AgriProtocol::ActionReturnRefill); }
void AgriVehicleStatus::clearBreakpoint() { _sendAction(AgriProtocol::ActionClearBreakpoint); }

void AgriVehicleStatus::pumpTest(double seconds, double percent)
{
    const float secs = std::isfinite(seconds) ? static_cast<float>(qBound(0.0, seconds, 120.0)) : 0.0f;
    const float pct  = std::isfinite(percent) ? static_cast<float>(qBound(5.0, percent, 100.0)) : 50.0f;
    qCDebug(AgriLog) << "vehicle" << vehicleId() << "pump test" << secs << "s" << pct << "%";
    sendCommand(MAV_CMD_USER_1, static_cast<float>(AgriProtocol::ActionPumpTest), secs, pct);
}

bool AgriVehicleStatus::isScriptText(const QString &text)
{
    // "AGR: ..." from iteragri_agri.lua, "Lua: ..." / "Scripting: ..." from AP_Scripting
    return text.startsWith(QLatin1String("AGR"), Qt::CaseInsensitive) ||
           text.contains(QLatin1String("lua"), Qt::CaseInsensitive) ||
           text.contains(QLatin1String("script"), Qt::CaseInsensitive);
}

void AgriVehicleStatus::handleStatusText(const QString &text)
{
    static constexpr qsizetype kMaxLines = 8;

    if (!isScriptText(text)) {
        return;
    }
    _scriptLog.append(QStringLiteral("%1  %2").arg(QTime::currentTime().toString(QStringLiteral("HH:mm:ss")), text));
    while (_scriptLog.size() > kMaxLines) {
        _scriptLog.removeFirst();
    }
    emit scriptLogChanged();
}
