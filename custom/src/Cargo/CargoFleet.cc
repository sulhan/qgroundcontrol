#include "CargoFleet.h"

#include "AppMessages.h"
#include "CargoComplexItem.h"
#include "CargoManager.h"
#include "CargoVehicleStatus.h"
#include "MissionController.h"
#include "MissionManager.h"
#include "MultiVehicleManager.h"
#include "PlanMasterController.h"
#include "QGCGeo.h"
#include "QGCLoggingCategory.h"
#include "QmlObjectListModel.h"
#include "Vehicle.h"

#include <QtCore/QSettings>

#include <algorithm>
#include <cmath>

QGC_LOGGING_CATEGORY(CargoFleetLog, "Custom.Cargo.Fleet")

namespace {

constexpr int kTickMs = 300;
const QString kGroup = QStringLiteral("IteragriCargoFormation");

QGeoCoordinate flat(const QGeoCoordinate &c)
{
    return QGeoCoordinate(c.latitude(), c.longitude());
}

cargo::NE toNE(const QGeoCoordinate &c, const QGeoCoordinate &origin)
{
    double n = 0.0, e = 0.0, d = 0.0;
    QGCGeo::convertGeoToNed(flat(c), flat(origin), n, e, d);
    return { n, e };
}

} // namespace

CargoFleet::CargoFleet(QObject *parent)
    : QObject(parent)
{
    QSettings s;
    s.beginGroup(kGroup);
    _count       = std::clamp(s.value(QStringLiteral("count"), _count).toInt(), 2, cargo::kMaxFormation);
    _spacing     = s.value(QStringLiteral("spacing"), _spacing).toDouble();
    _heightStep  = s.value(QStringLiteral("heightStep"), _heightStep).toDouble();
    _autoHeading = s.value(QStringLiteral("autoHeading"), _autoHeading).toBool();
    _heading     = s.value(QStringLiteral("heading"), _heading).toDouble();
    s.endGroup();

    _timer.setInterval(kTickMs);
    (void) connect(&_timer, &QTimer::timeout, this, &CargoFleet::_tick);
}

void CargoFleet::_save() const
{
    QSettings s;
    s.beginGroup(kGroup);
    s.setValue(QStringLiteral("count"), _count);
    s.setValue(QStringLiteral("spacing"), _spacing);
    s.setValue(QStringLiteral("heightStep"), _heightStep);
    s.setValue(QStringLiteral("autoHeading"), _autoHeading);
    s.setValue(QStringLiteral("heading"), _heading);
    s.endGroup();
}

void CargoFleet::setMode(int mode)
{
    if ((mode != _mode) && (mode >= ModeOwn) && (mode <= ModeLift)) {
        _mode = mode;
        emit settingsChanged();
    }
}

void CargoFleet::setCount(int count)
{
    count = std::clamp(count, 2, cargo::kMaxFormation);
    if (count != _count) {
        _count = count;
        _save();
        emit settingsChanged();
    }
}

void CargoFleet::setSpacing(double meters)
{
    meters = std::clamp(meters, 5.0, 100.0);
    if (!qFuzzyCompare(meters, _spacing)) {
        _spacing = meters;
        _save();
        emit settingsChanged();
    }
}

void CargoFleet::setHeightStep(double meters)
{
    meters = std::clamp(meters, 0.0, 20.0);
    if (!qFuzzyCompare(meters + 1.0, _heightStep + 1.0)) {
        _heightStep = meters;
        _save();
        emit settingsChanged();
    }
}

void CargoFleet::setAutoHeading(bool on)
{
    if (on != _autoHeading) {
        _autoHeading = on;
        _save();
        emit settingsChanged();
    }
}

void CargoFleet::setHeading(double degrees)
{
    degrees = std::fmod(std::fmod(degrees, 360.0) + 360.0, 360.0);
    if (!qFuzzyCompare(degrees + 1.0, _heading + 1.0)) {
        _heading = degrees;
        _save();
        emit settingsChanged();
    }
}

/*---------------------------------------------------------------------------*/
// Planning

CargoComplexItem *CargoFleet::cargoItem(PlanMasterController *pmc)
{
    if (!pmc || !pmc->missionController()) {
        return nullptr;
    }
    QmlObjectListModel *const items = pmc->missionController()->visualItems();
    for (int i = 0; items && (i < items->count()); ++i) {
        if (CargoComplexItem *const item = qobject_cast<CargoComplexItem *>(items->get(i))) {
            return item;
        }
    }
    return nullptr;
}

QList<Vehicle *> CargoFleet::candidates(PlanMasterController *pmc) const
{
    QList<Vehicle *> list;
    Vehicle *const leader = pmc ? pmc->managerVehicle() : nullptr;
    if (!leader || leader->isOfflineEditingVehicle()) {
        return list;
    }
    QmlObjectListModel *const vehicles = MultiVehicleManager::instance()->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        Vehicle *const v = vehicles->value<Vehicle *>(i);
        if (v && (v != leader)) {
            list.append(v);
        }
    }
    std::sort(list.begin(), list.end(), [](const Vehicle *a, const Vehicle *b) { return a->id() < b->id(); });
    list.prepend(leader);
    while (list.count() > _count) {
        list.removeLast();
    }
    return list;
}

QVariantList CargoFleet::candidateIds(QObject *planMasterController) const
{
    QVariantList ids;
    for (const Vehicle *v : candidates(qobject_cast<PlanMasterController *>(planMasterController))) {
        ids.append(v->id());
    }
    return ids;
}

double CargoFleet::_headingFor(const CargoComplexItem *item, const QGeoCoordinate &home) const
{
    if (!_autoHeading) {
        return _heading;
    }
    const QGeoCoordinate first = item ? item->coordinate() : QGeoCoordinate();
    return (home.isValid() && first.isValid()) ? home.azimuthTo(first) : 0.0;
}

cargo::FormationInput CargoFleet::_input(const QList<Vehicle *> &drones, double headingDeg) const
{
    cargo::FormationInput in;
    in.spacing    = _spacing;
    in.heightStep = _heightStep;
    in.headingDeg = headingDeg;
    for (Vehicle *v : drones) {
        in.homes.push_back(toNE(v->coordinate(), drones.first()->coordinate()));
    }
    return in;
}

QString CargoFleet::uploadError(QObject *planMasterController) const
{
    PlanMasterController *const pmc = qobject_cast<PlanMasterController *>(planMasterController);
    const CargoComplexItem *const item = cargoItem(pmc);
    if (!item) {
        return tr("Belum ada rencana cargo.");
    }
    const QList<Vehicle *> drones = candidates(pmc);
    if (drones.count() < _count) {
        return tr("Formasi %1 drone, yang terhubung baru %2.").arg(_count).arg(drones.count());
    }
    for (Vehicle *v : drones) {
        if (!v->coordinate().isValid()) {
            return tr("Drone %1 belum punya posisi GPS.").arg(v->id());
        }
        if (v->armed()) {
            return tr("Drone %1 masih armed. Upload formasi hanya saat semua drone di darat.").arg(v->id());
        }
        if (!v->multiRotor()) {
            return tr("Drone %1 bukan multicopter. Formasi baru untuk multicopter.").arg(v->id());
        }
        if (v->missionManager()->inProgress()) {
            return tr("Drone %1 masih mengirim / mengambil misi.").arg(v->id());
        }
    }
    const QGeoCoordinate home = pmc->missionController()->plannedHomePosition();
    if (home.isValid() && (home.distanceTo(drones.first()->coordinate()) > 10.0)) {
        return tr("Titik A di rencana berjarak %1 m dari Drone %2 (depan). Pindahkan A ke posisi drone.")
            .arg(qRound(home.distanceTo(drones.first()->coordinate()))).arg(drones.first()->id());
    }
    const QString high = item->planErrorAt(_heightStep * (_count - 1));
    if (!high.isEmpty()) {
        return high;
    }
    return QString::fromStdString(cargo::validateFormation(_input(drones, _headingFor(item, home))));
}

QStringList CargoFleet::uploadWarnings(QObject *planMasterController) const
{
    QStringList list;
    PlanMasterController *const pmc = qobject_cast<PlanMasterController *>(planMasterController);
    const CargoComplexItem *const item = cargoItem(pmc);
    if (!item) {
        return list;
    }
    if (_heightStep < 2.0) {
        list << tr("Beda tinggi kurang dari 2 m: saat RTL drone bisa bersilangan pada tinggi yang sama.");
    }
    for (Vehicle *v : candidates(pmc)) {
        double rtl = CargoManager::vehicleParam(v, QStringLiteral("RTL_ALT_M"));       // ArduPilot 4.7
        if (std::isnan(rtl)) {
            rtl = CargoManager::vehicleParam(v, QStringLiteral("RTL_ALT")) / 100.0;    // up to 4.6: cm
        }
        if (rtl > const_cast<CargoComplexItem *>(item)->routeAlt()->rawValue().toDouble()) {
            list << tr("Drone %1: tinggi RTL %2 m lebih tinggi dari rute. Saat RTL semua drone naik ke tinggi yang sama; turunkan RTL_ALT.")
                        .arg(v->id()).arg(qRound(rtl));
        }
    }
    return list;
}

QVariantList CargoFleet::slotsAround(QObject *planMasterController, const QGeoCoordinate &center) const
{
    QVariantList list;
    PlanMasterController *const pmc = qobject_cast<PlanMasterController *>(planMasterController);
    if (!pmc || !center.isValid()) {
        return list;
    }
    const double h = _headingFor(cargoItem(pmc), pmc->missionController()->plannedHomePosition());
    for (const cargo::NE &s : cargo::formationSlots(_count, _spacing, h)) {
        const double dist = std::hypot(s.n, s.e);
        list.append(QVariant::fromValue(center.atDistanceAndAzimuth(dist, qRadiansToDegrees(std::atan2(s.e, s.n)))));
    }
    return list;
}

bool CargoFleet::uploadFollowers(QObject *planMasterController)
{
    PlanMasterController *const pmc = qobject_cast<PlanMasterController *>(planMasterController);
    const QString error = uploadError(pmc);
    if (!error.isEmpty()) {
        QGC::showAppMessage(error);
        return false;
    }
    const QList<Vehicle *> drones = candidates(pmc);
    const CargoComplexItem *const item0 = cargoItem(pmc);
    const double h = _headingFor(item0, pmc->missionController()->plannedHomePosition());
    const std::vector<cargo::NE> places = cargo::formationSlots(_count, _spacing, h);
    const std::vector<int> slotOf = cargo::assignSlots(_input(drones, h).homes, places);

    _members.clear();
    _goneAt = -1;
    _uploading = 0;
    for (int n = 0; n < drones.count(); ++n) {
        Member m;
        m.vehicle = drones[n];
        m.id      = drones[n]->id();
        m.slot    = slotOf[static_cast<size_t>(n)];
        _members.append(m);
    }
    std::sort(_members.begin(), _members.end(), [](const Member &a, const Member &b) { return a.slot < b.slot; });

    QmlObjectListModel *const visualItems = pmc->missionController()->visualItems();
    for (const Member &m : std::as_const(_members)) {
        Vehicle *const v = m.vehicle.data();
        const int id = m.id;
        ++_uploading;
        (void) connect(v->missionManager(), &PlanManager::sendComplete, this, [this, id](bool failed) {
            _uploading = qMax(0, _uploading - 1);
            for (Member &member : _members) {
                if (member.id == id) {
                    member.failed = failed;
                }
            }
            if (failed) {
                QGC::showAppMessage(tr("Upload formasi ke Drone %1 gagal. Jangan terbang: upload ulang.").arg(id));
            }
            emit stateChanged();
        }, Qt::SingleShotConnection);
        if (m.slot == 0) {
            continue;   // the leader gets the plan itself through the normal upload, right after this
        }
        const cargo::NE &place = places[static_cast<size_t>(m.slot)];
        const double altOffset = _heightStep * m.slot;

        QList<MissionItem *> items;
        for (int i = 0; i < visualItems->count(); ++i) {
            VisualMissionItem *const visual = visualItems->value<VisualMissionItem *>(i);
            if (CargoComplexItem *const c = qobject_cast<CargoComplexItem *>(visual)) {
                c->appendFormationItems(items, v, place.n, place.e, altOffset);
                continue;
            }
            const qsizetype first = items.count();
            visual->appendMissionItems(items, v);
            for (qsizetype k = first; k < items.count(); ++k) {
                MissionItem *const item = items[k];
                if (k == 0) {
                    // home entry: ArduPilot replaces it by the drone's own home when arming
                    item->setParam5(v->coordinate().latitude());
                    item->setParam6(v->coordinate().longitude());
                } else if (item->command() == MAV_CMD_NAV_TAKEOFF) {
                    // straight up, to the drone's own height
                    item->setParam5(v->coordinate().latitude());
                    item->setParam6(v->coordinate().longitude());
                    item->setParam7(item->param7() + altOffset);
                }
            }
        }

        qCDebug(CargoFleetLog) << "drone" << id << "slot" << m.slot + 1 << "offset" << place.n << place.e << altOffset << "items" << items.count();
        v->missionManager()->writeMissionItems(items);   // takes ownership of the items
    }
    _timer.start();
    emit stateChanged();
    return true;
}

/*---------------------------------------------------------------------------*/
// Drones with a mission of their own

namespace {

/// The item is a place to fly to
bool hasPlace(const MissionItem *item)
{
    switch (item->command()) {
    case MAV_CMD_NAV_WAYPOINT:
    case MAV_CMD_NAV_SPLINE_WAYPOINT:
    case MAV_CMD_NAV_LOITER_UNLIM:
    case MAV_CMD_NAV_LOITER_TURNS:
    case MAV_CMD_NAV_LOITER_TIME:
    case MAV_CMD_NAV_LAND:
    case MAV_CMD_NAV_PAYLOAD_PLACE:
        return (item->sequenceNumber() > 0) && ((item->param5() != 0.0) || (item->param6() != 0.0));
    default:
        return false;
    }
}

} // namespace

QVariantList CargoFleet::drones(QObject *planMasterController) const
{
    QVariantList list;
    PlanMasterController *const pmc = qobject_cast<PlanMasterController *>(planMasterController);
    QmlObjectListModel *const vehicles = MultiVehicleManager::instance()->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        Vehicle *const v = vehicles->value<Vehicle *>(i);
        if (!v) {
            continue;
        }
        int waypoints = 0;
        for (const MissionItem *item : v->missionManager()->missionItems()) {
            waypoints += hasPlace(item) ? 1 : 0;
        }
        list.append(QVariantMap{
            { QStringLiteral("id"),        v->id() },
            { QStringLiteral("current"),   pmc && (pmc->managerVehicle() == v) },
            { QStringLiteral("waypoints"), waypoints },
            { QStringLiteral("vehicle"),   QVariant::fromValue(static_cast<QObject *>(v)) },
        });
    }
    std::sort(list.begin(), list.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap()[QStringLiteral("id")].toInt() < b.toMap()[QStringLiteral("id")].toInt();
    });
    return list;
}

namespace {

constexpr double kConflictHorizontalM = 10.0;
constexpr double kConflictVerticalM   = 5.0;
constexpr double kConflictLaunchM     = 15.0;

/// Way home of an ArduCopter in RTL: up to RTL_ALT unless it is higher already
double rtlHeight(Vehicle *v, double now)
{
    double alt = CargoManager::vehicleParam(v, QStringLiteral("RTL_ALT_M"));
    if (std::isnan(alt)) {
        alt = CargoManager::vehicleParam(v, QStringLiteral("RTL_ALT")) / 100.0;
    }
    return std::isnan(alt) ? now : std::max(now, alt);
}

void goHome(std::vector<cargo::PathPoint> &path, Vehicle *v)
{
    const cargo::PathPoint last = path.back();
    const cargo::PathPoint home = path.front();
    const double h = home.h + rtlHeight(v, last.h - home.h);
    path.push_back({ last.n, last.e, h });
    path.push_back({ home.n, home.e, h });
    path.push_back(home);
}

} // namespace

QStringList CargoFleet::routeConflicts(QObject *planMasterController) const
{
    QStringList list;
    PlanMasterController *const pmc = qobject_cast<PlanMasterController *>(planMasterController);
    CargoComplexItem *const item = cargoItem(pmc);
    if (!item || (item->pointCount() == 0)) {
        return list;
    }
    const QGeoCoordinate origin = pmc->missionController()->plannedHomePosition();
    if (!origin.isValid()) {
        return list;
    }

    // heights: relative to A of the plan. Other drones: height of their launch place from GPS
    std::vector<cargo::PathPoint> mine = { { 0.0, 0.0, 0.0 } };
    for (int i = 0; i < item->pointCount(); ++i) {
        const QVariantMap p = item->point(i);
        const cargo::NE ne = toNE(p[QStringLiteral("coordinate")].value<QGeoCoordinate>(), origin);
        const double h = p[QStringLiteral("alt")].toDouble();
        if (i == 0) {
            mine.push_back({ 0.0, 0.0, h });
        }
        mine.push_back({ ne.n, ne.e, h });
        if (p[QStringLiteral("action")].toInt() > static_cast<int>(cargo::Action::AtWaypoint)) {
            mine.push_back({ ne.n, ne.e, p[QStringLiteral("ground")].toDouble() });
            mine.push_back({ ne.n, ne.e, h });
        }
    }
    Vehicle *const self = pmc->managerVehicle();
    if (item->returnsHome()) {
        goHome(mine, self);
    }
    const bool offline = !self || self->isOfflineEditingVehicle();
    const double originAmsl = offline ? qQNaN() : self->homePosition().altitude();

    QmlObjectListModel *const vehicles = MultiVehicleManager::instance()->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        Vehicle *const v = vehicles->value<Vehicle *>(i);
        if (!v || (v == self)) {
            continue;
        }
        const QGeoCoordinate home = v->homePosition().isValid() ? v->homePosition() : v->coordinate();
        if (!home.isValid()) {
            continue;
        }
        const cargo::NE at = toNE(home, origin);
        const double diff = home.altitude() - originAmsl;
        const double h0 = std::isfinite(diff) ? diff : 0.0;
        std::vector<cargo::PathPoint> path = { { at.n, at.e, h0 } };
        for (const MissionItem *m : v->missionManager()->missionItems()) {
            if (m->sequenceNumber() == 0) {
                continue;
            }
            const cargo::PathPoint last = path.back();
            if (m->command() == MAV_CMD_NAV_TAKEOFF) {
                path.push_back({ last.n, last.e, h0 + m->param7() });
            } else if (m->command() == MAV_CMD_NAV_RETURN_TO_LAUNCH) {
                goHome(path, v);
            } else if (hasPlace(m)) {
                const cargo::NE ne = toNE(QGeoCoordinate(m->param5(), m->param6()), origin);
                if ((m->command() == MAV_CMD_NAV_LAND) || (m->command() == MAV_CMD_NAV_PAYLOAD_PLACE)) {
                    // there at the height of the route, then down; after a delivery up again
                    path.push_back({ ne.n, ne.e, last.h });
                    path.push_back({ ne.n, ne.e, h0 });
                    if (m->command() == MAV_CMD_NAV_PAYLOAD_PLACE) {
                        path.push_back({ ne.n, ne.e, last.h });
                    }
                } else {
                    path.push_back({ ne.n, ne.e, h0 + m->param7() });
                }
            }
        }
        const cargo::PathConflict c = cargo::pathConflict(mine, path, kConflictHorizontalM, kConflictVerticalM, kConflictLaunchM);
        if (c.found) {
            list << tr("Rute ini berjarak %1 m dari rute Drone %2 pada tinggi hampir sama (%3 m dan %4 m). Beri beda tinggi minimal 5 m, atau berangkat bergantian.")
                        .arg(qRound(c.distance)).arg(v->id()).arg(qRound(c.heightA)).arg(qRound(c.heightB));
        }
    }
    return list;
}

/*---------------------------------------------------------------------------*/
// Flying

bool CargoFleet::_inMission(Vehicle *vehicle)
{
    return vehicle && vehicle->armed() && vehicle->flying() && (vehicle->flightMode() == vehicle->missionFlightMode());
}

int CargoFleet::_waitingAt(Vehicle *vehicle)
{
    if (!_inMission(vehicle)) {
        return -1;
    }
    const int index = vehicle->missionManager()->currentIndex();
    const QList<MissionItem *> &items = vehicle->missionManager()->missionItems();
    return ((index >= 0) && (index < items.count()) && (items[index]->command() == MAV_CMD_NAV_LOITER_UNLIM)) ? index : -1;
}

bool CargoFleet::_firstWait(Vehicle *vehicle, int index)
{
    const QList<MissionItem *> &items = vehicle->missionManager()->missionItems();
    for (int i = 0; (i < index) && (i < items.count()); ++i) {
        if (items[i]->command() == MAV_CMD_NAV_LOITER_UNLIM) {
            return false;
        }
    }
    return true;
}

bool CargoFleet::canGo() const
{
    // every drone that flies its mission must wait at the same place; at least one does
    int place = -1;
    for (const Member &m : _members) {
        Vehicle *const v = m.vehicle.data();
        if (m.failed) {
            return false;
        }
        if (!_inMission(v)) {
            continue;
        }
        const int at = _waitingAt(v);
        if ((at < 0) || ((place >= 0) && (at != place))) {
            return false;
        }
        place = at;
    }
    return place >= 0;
}

QVariantList CargoFleet::members() const
{
    QVariantList list;
    for (const Member &m : _members) {
        Vehicle *const v = m.vehicle.data();
        const bool waiting = _waitingAt(v) >= 0;
        QString text;
        if (!v)                    text = tr("terputus");
        else if (m.failed)         text = tr("upload gagal");
        else if (waiting)          text = tr("menunggu");
        else if (_inMission(v))    text = tr("di rute");
        else if (v->flying())      text = v->flightMode();
        else                       text = tr("di darat");
        list.append(QVariantMap{
            { QStringLiteral("id"),      m.id },
            { QStringLiteral("slot"),    m.slot + 1 },
            { QStringLiteral("text"),    text },
            { QStringLiteral("waiting"), waiting },
            { QStringLiteral("flying"),  v && v->flying() },
        });
    }
    return list;
}

QString CargoFleet::stateText() const
{
    if (_members.isEmpty()) {
        return QString();
    }
    if (_uploading > 0) {
        return tr("Mengirim misi formasi…");
    }
    int waiting = 0;
    int mission = 0;
    int flying  = 0;
    for (const Member &m : _members) {
        if (m.failed) {
            return tr("Upload Drone %1 gagal: upload ulang").arg(m.id);
        }
        waiting += (_waitingAt(m.vehicle.data()) >= 0) ? 1 : 0;
        mission += _inMission(m.vehicle.data()) ? 1 : 0;
        flying  += (m.vehicle && m.vehicle->flying()) ? 1 : 0;
    }
    const int total = static_cast<int>(_members.count());
    if (flying == 0) {
        return tr("%1 drone siap. Mulai semua untuk berkumpul").arg(total);
    }
    if (waiting > 0) {
        return (waiting == total) ? tr("Semua berkumpul (%1/%1)").arg(total)
                                  : tr("Berkumpul %1/%2").arg(waiting).arg(total);
    }
    return (mission > 0) ? tr("Formasi terbang (%1/%2)").arg(mission).arg(total) : tr("Kembali");
}

void CargoFleet::_tick()
{
    if (_members.isEmpty()) {
        _timer.stop();
        return;
    }
    // Automatic only when the whole formation has arrived; a missing drone needs the operator.
    // The first waiting place always needs the operator.
    bool allWaiting = true;
    int place = -1;
    Vehicle *any = nullptr;
    for (const Member &m : std::as_const(_members)) {
        const int at = _waitingAt(m.vehicle.data());
        if ((at < 0) || ((place >= 0) && (at != place))) {
            allWaiting = false;
            break;
        }
        place = at;
        any = m.vehicle.data();
    }
    if (allWaiting && any && (place != _goneAt) && !_firstWait(any, place)) {
        go();
    }
    emit stateChanged();
}

void CargoFleet::go()
{
    if (!canGo()) {
        return;
    }
    for (const Member &m : std::as_const(_members)) {
        const int at = _waitingAt(m.vehicle.data());
        if (at >= 0) {
            _goneAt = at;
            m.vehicle->setCurrentMissionSequence(at + 1);
        }
    }
    qCDebug(CargoFleetLog) << "go from item" << _goneAt;
    emit stateChanged();
}

void CargoFleet::releaseAll()
{
    for (const Member &m : std::as_const(_members)) {
        if (m.vehicle) {
            m.vehicle->sendMavCommand(m.vehicle->defaultComponentId(), MAV_CMD_DO_GRIPPER, true, 1.0f,
                                      static_cast<float>(GRIPPER_ACTION_RELEASE));
        }
    }
}

void CargoFleet::returnAll()
{
    for (const Member &m : std::as_const(_members)) {
        if (m.vehicle && m.vehicle->flying()) {
            m.vehicle->guidedModeRTL(false);
        }
    }
}

void CargoFleet::disband()
{
    _members.clear();
    _uploading = 0;
    _goneAt = -1;
    emit stateChanged();
}
