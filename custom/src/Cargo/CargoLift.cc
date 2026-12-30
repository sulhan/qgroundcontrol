#include "CargoLift.h"

#include "AppMessages.h"
#include "CargoComplexItem.h"
#include "CargoFleet.h"
#include "CargoFormation.h"
#include "CargoManager.h"
#include "LinkInterface.h"
#include "MAVLinkProtocol.h"
#include "MissionController.h"
#include "MissionManager.h"
#include "MultiVehicleManager.h"
#include "ParameterManager.h"
#include "PlanMasterController.h"
#include "QGCGeo.h"
#include "QGCLoggingCategory.h"
#include "QmlObjectListModel.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"

#include <algorithm>
#include <cmath>

QGC_LOGGING_CATEGORY(CargoLiftLog, "Custom.Cargo.Lift")

namespace {

constexpr int    kReportTimeoutMs = 3000;
constexpr int    kActStart = 1, kActPause = 2, kActResume = 3, kActLower = 4, kActBack = 5, kActRelease = 6;
constexpr int    kWhyPause = 1;
constexpr int    kActHello = 0;
constexpr int    kHelloMs = 1000;
constexpr int    kTunnelLeader = 40101;         // payload types of the script
constexpr int    kTunnelMember = 40102;
constexpr double kDefaultMinDistance = 2.5;     // MLT_MIN_D of the script
/// Without RTK two receivers next to each other wander apart by metres and nobody can see it. The drones
/// then stand at least 1.6 x this = 8 m apart
constexpr double kMinDistanceNoRtk = 5.0;
constexpr int    kGpsLockRtkFixed = 6;          // GPS_FIX_TYPE_RTK_FIXED
constexpr double kMaxHomeOffsetM = 10.0;

} // namespace

CargoLift::CargoLift(CargoFleet *fleet, QObject *parent)
    : QObject(parent)
    , _fleet(fleet)
{
    _timer.setInterval(500);
    (void) connect(&_timer, &QTimer::timeout, this, [this]() {
        const QList<int> ids = _reports.keys();
        for (const int id : ids) {
            if (!_fresh(id)) {
                _reports.remove(id);
            }
        }
        if (_reports.isEmpty()) {
            _timer.stop();
        }
        emit stateChanged();
    });
    _helloTimer.setInterval(kHelloMs);
    (void) connect(&_helloTimer, &QTimer::timeout, this, &CargoLift::_hello);
    _helloTimer.start();
}

/*---------------------------------------------------------------------------*/
// Relay between the drones

/// Tells every drone of a multi-lift on which of its ports Iteragri is
void CargoLift::_hello()
{
    QmlObjectListModel *const vehicles = MultiVehicleManager::instance()->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        Vehicle *const v = vehicles->value<Vehicle *>(i);
        if (v && (CargoManager::vehicleParam(v, QStringLiteral("MLT_ENABLE")) > 0.0)) {
            _sendNow(v, MAV_CMD_USER_2, static_cast<float>(kActHello), 0.0f);
        }
    }
}

void CargoLift::relay(Vehicle *from, const mavlink_message_t &message)
{
    if (!from || (message.sysid != from->id())) {
        return;
    }
    mavlink_tunnel_t tunnel{};
    mavlink_msg_tunnel_decode(&message, &tunnel);
    const bool leaderPacket = (tunnel.payload_type == kTunnelLeader);
    if (!leaderPacket && (tunnel.payload_type != kTunnelMember)) {
        return;
    }
    if (CargoManager::vehicleParam(from, QStringLiteral("MLT_CHAN")) >= 0.0) {
        return;     // these drones have a radio of their own
    }
    const int leader = static_cast<int>(std::lround(CargoManager::vehicleParam(from, QStringLiteral("MLT_LEAD"))));
    if (leaderPacket != (from->id() == leader)) {
        return;     // the leader needs no packet of itself, and nobody else may lead
    }
    QmlObjectListModel *const vehicles = MultiVehicleManager::instance()->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        Vehicle *const v = vehicles->value<Vehicle *>(i);
        if (!v || (v == from) || !(leaderPacket || (v->id() == leader))
                || !(CargoManager::vehicleParam(v, QStringLiteral("MLT_ENABLE")) > 0.0)) {
            continue;
        }
        // unchanged: the script knows the sender by the system id of the packet
        if (const SharedLinkInterfacePtr link = v->vehicleLinkManager()->primaryLink().lock()) {
            (void) v->sendMessageOnLinkThreadSafe(link.get(), message);
        }
    }
}

/*---------------------------------------------------------------------------*/
// Reports

void CargoLift::handleNamedValue(Vehicle *vehicle, const QString &name, float value)
{
    if (!vehicle) {
        return;
    }
    Report &r = _reports[vehicle->id()];
    r.values[name] = value;
    r.age.start();
    if (!_timer.isActive()) {
        _timer.start();
        emit stateChanged();
    }
}

bool CargoLift::_fresh(int id) const
{
    const auto it = _reports.constFind(id);
    return (it != _reports.constEnd()) && (it->age.elapsed() < kReportTimeoutMs);
}

int CargoLift::_leader() const
{
    for (auto it = _reports.constBegin(); it != _reports.constEnd(); ++it) {
        if (it->values.contains(QStringLiteral("ML_PH")) && _fresh(it.key())) {
            return it.key();
        }
    }
    return -1;
}

double CargoLift::_value(int id, const char *name, double unknown) const
{
    const auto it = _reports.constFind(id);
    return (it != _reports.constEnd()) ? static_cast<double>(it->values.value(QLatin1String(name), static_cast<float>(unknown))) : unknown;
}

QList<Vehicle *> CargoLift::_reporting() const
{
    QList<Vehicle *> list;
    for (auto it = _reports.constBegin(); it != _reports.constEnd(); ++it) {
        Vehicle *const v = MultiVehicleManager::instance()->getVehicleById(it.key());
        if (v && _fresh(it.key())) {
            list.append(v);
        }
    }
    std::sort(list.begin(), list.end(), [](const Vehicle *a, const Vehicle *b) { return a->id() < b->id(); });
    return list;
}

bool CargoLift::active() const
{
    return _leader() >= 0;
}

int CargoLift::phase() const
{
    return static_cast<int>(std::lround(_value(_leader(), "ML_PH", Off)));
}

bool CargoLift::flying() const
{
    return phase() != Off;
}

bool CargoLift::paused() const
{
    return flying() && (std::lround(_value(_leader(), "ML_WHY", 0.0)) == kWhyPause);
}

bool CargoLift::stopped() const
{
    return flying() && (std::lround(_value(_leader(), "ML_WHY", 0.0)) != 0);
}

double CargoLift::minDistance() const
{
    return _value(_leader(), "ML_DM", -1.0);
}

bool CargoLift::involves(int vehicleId) const
{
    return active() && _fresh(vehicleId);
}

QString CargoLift::stateText() const
{
    const int leader = _leader();
    if (leader < 0) {
        return QString();
    }
    const int why = static_cast<int>(std::lround(_value(leader, "ML_WHY", 0.0)));
    if (flying() && (why > 0)) {
        switch (why) {
        case 1:  return tr("Dijeda");
        case 2:  return tr("Berhenti: link ke salah satu drone terputus");
        case 3:  return tr("Berhenti: ada drone keluar dari GUIDED");
        case 4:  return tr("Berhenti: ada drone jauh dari posisinya");
        default: return tr("Berhenti: jarak antar drone terlalu dekat");
        }
    }
    switch (phase()) {
    case Arming:    return tr("Menyalakan motor");
    case Takeoff:   return tr("Lepas landas, tali masih kendur");
    case Lifting:   return tr("Mengangkat muatan");
    case Route:     return tr("Membawa muatan, titik %1").arg(std::lround(_value(leader, "ML_WP", 1.0)));
    case Lowering:  return tr("Menurunkan muatan");
    case Releasing: return tr("Melepas muatan");
    case Climbing:  return tr("Naik tanpa muatan");
    case Back:      return tr("Pulang");
    case Landing:   return tr("Mendarat");
    default:        break;
    }
    const int heard = static_cast<int>(std::lround(_value(leader, "ML_N", 0.0)));
    const double count = CargoManager::vehicleParam(MultiVehicleManager::instance()->getVehicleById(leader), QStringLiteral("MLT_COUNT"));
    if (std::isfinite(count) && (heard != std::lround(count))) {
        return tr("Baru %1 dari %2 drone terhubung").arg(heard).arg(std::lround(count));
    }
    return tr("%1 drone siap").arg(heard);
}

QVariantList CargoLift::members() const
{
    QVariantList list;
    const int leader = _leader();
    for (Vehicle *v : _reporting()) {
        const double error = _value(v->id(), "ML_ER", 0.0);
        const double throttle = _value(v->id(), "ML_TH", 0.0) * 100.0;
        const bool warn = flying() && ((error > 1.0) || (throttle > 75.0));
        list.append(QVariantMap{
            { QStringLiteral("id"),     v->id() },
            { QStringLiteral("leader"), v->id() == leader },
            { QStringLiteral("text"),   v->armed() ? tr("gas %1% · geser %2 m").arg(qRound(throttle)).arg(error, 0, 'f', 1) : tr("di darat") },
            { QStringLiteral("warn"),   warn },
        });
    }
    return list;
}

/*---------------------------------------------------------------------------*/
// Planning

bool CargoLift::_hasRtk(Vehicle *vehicle)
{
    Fact *const lock = vehicle->gpsFactGroup()->getFact(QStringLiteral("lock"));
    return lock && (lock->rawValue().toInt() == kGpsLockRtkFixed);
}

/// MLT_MIN_D to use for these drones
double CargoLift::_leastDistance(const QList<Vehicle *> &drones)
{
    double minD = CargoManager::vehicleParam(drones.first(), QStringLiteral("MLT_MIN_D"));
    if (std::isnan(minD)) {
        minD = kDefaultMinDistance;
    }
    const bool rtk = std::all_of(drones.begin(), drones.end(), &CargoLift::_hasRtk);
    return rtk ? minD : std::max(minD, kMinDistanceNoRtk);
}

CargoComplexItem *CargoLift::_cargoItem(PlanMasterController *pmc)
{
    return CargoFleet::cargoItem(pmc);
}

QString CargoLift::uploadError(QObject *planMasterController) const
{
    PlanMasterController *const pmc = qobject_cast<PlanMasterController *>(planMasterController);
    const CargoComplexItem *const item = _cargoItem(pmc);
    if (!item) {
        return tr("Belum ada rencana cargo.");
    }
    if (flying()) {
        return tr("Multi-lift sedang berjalan.");
    }
    const QList<Vehicle *> drones = _fleet->candidates(pmc);
    if (drones.count() < _fleet->count()) {
        return tr("Multi-lift %1 drone, yang terhubung baru %2.").arg(_fleet->count()).arg(drones.count());
    }
    std::vector<cargo::NE> places;
    for (Vehicle *v : drones) {
        if (!v->coordinate().isValid()) {
            return tr("Drone %1 belum punya posisi GPS.").arg(v->id());
        }
        if (v->armed()) {
            return tr("Drone %1 masih armed.").arg(v->id());
        }
        if (!v->multiRotor() || !v->apmFirmware()) {
            return tr("Drone %1 bukan ArduCopter. Multi-lift hanya untuk ArduCopter.").arg(v->id());
        }
        if (std::isnan(CargoManager::vehicleParam(v, QStringLiteral("MLT_ENABLE")))) {
            return tr("Script multi-lift belum jalan di Drone %1. Salin script ke kartu SD, SCR_ENABLE = 1, reboot, lalu muat ulang parameter.").arg(v->id());
        }
        double n = 0.0, e = 0.0, d = 0.0;
        QGCGeo::convertGeoToNed(QGeoCoordinate(v->coordinate().latitude(), v->coordinate().longitude()),
                                QGeoCoordinate(drones.first()->coordinate().latitude(), drones.first()->coordinate().longitude()), n, e, d);
        places.push_back({ n, e });
    }
    const QGeoCoordinate home = pmc->missionController()->plannedHomePosition();
    if (home.isValid() && (home.distanceTo(drones.first()->coordinate()) > kMaxHomeOffsetM)) {
        return tr("Titik A di rencana berjarak %1 m dari Drone %2. Pindahkan A ke tempat muatan.")
            .arg(qRound(home.distanceTo(drones.first()->coordinate()))).arg(drones.first()->id());
    }
    return QString::fromStdString(cargo::validateLiftPlaces(places, item->ropeLengthM(), _leastDistance(drones)));
}

QStringList CargoLift::uploadWarnings(QObject *planMasterController) const
{
    QStringList list;
    const QList<Vehicle *> drones = _fleet->candidates(qobject_cast<PlanMasterController *>(planMasterController));
    if (!drones.isEmpty() && !std::all_of(drones.begin(), drones.end(), &CargoLift::_hasRtk)) {
        list << tr("Tanpa RTK: jarak antar drone minimal 8 m atau ukuran drone + 5 m, tali panjang (4 drone: ± 12 m), penerbangan singkat. Geseran GPS tidak terlihat di layar: awasi jarak dengan mata.");
    }
    list << tr("Tiap drone harus sanggup memikul minimal %1% berat muatan: saat bermanuver beban tidak terbagi rata.")
                .arg(_fleet->count() == 2 ? 70 : 50);
    for (Vehicle *v : drones) {
        const double low = CargoManager::vehicleParam(v, QStringLiteral("BATT_FS_LOW_ACT"));
        const double gcs = CargoManager::vehicleParam(v, QStringLiteral("FS_GCS_ENABLE"));
        if ((low > 0.0) || (gcs > 0.0)) {
            list << tr("Drone %1: failsafe baterai / GCS bisa memulangkannya sendirian saat terikat muatan. Muat Cargo_multilift.param.").arg(v->id());
        }
    }
    return list;
}

bool CargoLift::_set(Vehicle *vehicle, const char *name, double value)
{
    const QString n = QLatin1String(name);
    const double now = CargoManager::vehicleParam(vehicle, n);
    if (std::isnan(now)) {
        return false;
    }
    if (std::fabs(now - value) > 1e-4) {
        vehicle->parameterManager()->getParameter(ParameterManager::defaultComponentId, n)->setRawValue(value);
    }
    return true;
}

bool CargoLift::prepare(QObject *planMasterController)
{
    PlanMasterController *const pmc = qobject_cast<PlanMasterController *>(planMasterController);
    const QString error = uploadError(pmc);
    if (!error.isEmpty()) {
        QGC::showAppMessage(error);
        return false;
    }
    const CargoComplexItem *const item = _cargoItem(pmc);
    const QList<Vehicle *> drones = _fleet->candidates(pmc);
    bool ok = true;
    const double minD = _leastDistance(drones);
    for (Vehicle *v : drones) {
        ok = _set(v, "MLT_MIN_D", minD) && ok;
        ok = _set(v, "MLT_LEAD", drones.first()->id()) && ok;
        ok = _set(v, "MLT_COUNT", static_cast<double>(drones.count())) && ok;
        ok = _set(v, "MLT_ROPE", item->ropeLengthM()) && ok;
        ok = _set(v, "MLT_SPD", item->liftSpeedMs()) && ok;
        ok = _set(v, "MLT_GNDB", item->lastGroundM()) && ok;
        ok = _set(v, "MLT_END", item->returnsHome() ? 0.0 : 1.0) && ok;
        ok = _set(v, "MLT_ENABLE", 1.0) && ok;
    }
    if (!ok) {
        QGC::showAppMessage(tr("Parameter MLT_ tidak lengkap: script multi-lift di drone beda versi."));
    }
    return ok;
}

bool CargoLift::disableFor(QObject *vehicle)
{
    Vehicle *const v = qobject_cast<Vehicle *>(vehicle);
    if (!v || !(CargoManager::vehicleParam(v, QStringLiteral("MLT_ENABLE")) > 0.0)) {
        return true;
    }
    if (flying() && involves(v->id())) {
        QGC::showAppMessage(tr("Drone %1 sedang mengangkat bersama. Selesaikan multi-lift dulu.").arg(v->id()));
        return false;
    }
    return _set(v, "MLT_ENABLE", 0.0);
}

void CargoLift::disband()
{
    if (flying()) {
        return;
    }
    for (Vehicle *v : _reporting()) {
        (void) _set(v, "MLT_ENABLE", 0.0);
    }
    _reports.clear();
    emit stateChanged();
}

/*---------------------------------------------------------------------------*/
// Commands

/// Straight to the link: QGC's queue holds a command back while the previous one of the same kind
/// waits for its answer. "Lepas" and "Jeda" must not wait. The script answers in words (STATUSTEXT).
void CargoLift::_sendNow(Vehicle *vehicle, int command, float p1, float p2)
{
    const SharedLinkInterfacePtr link = vehicle ? vehicle->vehicleLinkManager()->primaryLink().lock() : SharedLinkInterfacePtr();
    if (!link) {
        return;
    }
    mavlink_message_t msg{};
    (void) mavlink_msg_command_long_pack_chan(
        static_cast<uint8_t>(MAVLinkProtocol::instance()->getSystemId()),
        static_cast<uint8_t>(MAVLinkProtocol::getComponentId()),
        link->mavlinkChannel(), &msg,
        static_cast<uint8_t>(vehicle->id()), static_cast<uint8_t>(vehicle->defaultComponentId()),
        static_cast<uint16_t>(command), 0 /* confirmation */, p1, p2, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f);
    (void) vehicle->sendMessageOnLinkThreadSafe(link.get(), msg);
}

void CargoLift::_command(int action)
{
    Vehicle *const v = MultiVehicleManager::instance()->getVehicleById(_leader());
    qCDebug(CargoLiftLog) << "command" << action << "to leader" << (v ? v->id() : -1);
    _sendNow(v, MAV_CMD_USER_2, static_cast<float>(action), 0.0f);
}

void CargoLift::start()     { _command(kActStart); }
void CargoLift::pause()     { _command(kActPause); }
void CargoLift::resume()    { _command(kActResume); }
void CargoLift::lowerHere() { _command(kActLower); }
void CargoLift::bringBack() { _command(kActBack); }

void CargoLift::releaseAll()
{
    // the leader tells the others; every drone also gets it directly, in case the leader is not heard
    if (flying()) {
        _command(kActRelease);
    }
    for (Vehicle *v : _reporting()) {
        _sendNow(v, MAV_CMD_DO_GRIPPER, 1.0f, static_cast<float>(GRIPPER_ACTION_RELEASE));
    }
}

void CargoLift::lockAll()
{
    for (Vehicle *v : _reporting()) {
        _sendNow(v, MAV_CMD_DO_GRIPPER, 1.0f, static_cast<float>(GRIPPER_ACTION_GRAB));
    }
}
