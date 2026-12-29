#include "CargoComplexItem.h"

#include "CargoManager.h"
#include "AppMessages.h"
#include "JsonParsing.h"
#include "MissionController.h"
#include "PlanMasterController.h"
#include "QGCApplication.h"
#include "QGCLoggingCategory.h"
#include "TerrainQuery.h"
#include "Vehicle.h"

#include <QtCore/QJsonArray>
#include <QtCore/QJsonObject>
#include <QtCore/QPointer>
#include <QtCore/QtMath>

#include <cmath>

QGC_LOGGING_CATEGORY(CargoComplexItemLog, "Custom.Cargo.CargoComplexItem")

namespace {

constexpr double kNaN = std::numeric_limits<double>::quiet_NaN();
constexpr int    kPlanVersion = 2;

const QString kModeKey      = QStringLiteral("mode");
const QString kTeamKey      = QStringLiteral("team");
const QString kFormationKey = QStringLiteral("formation");     // plans of the first cargo version
const QString kPointsKey    = QStringLiteral("points");

QGeoCoordinate flat(const QGeoCoordinate &c)
{
    return QGeoCoordinate(c.latitude(), c.longitude());
}

QGeoCoordinate moved(const QGeoCoordinate &c, double north, double east)
{
    if ((north == 0.0) && (east == 0.0)) {
        return c;
    }
    // metres to degrees: exact enough at formation scale (tens of metres)
    constexpr double kMetersPerDegree = 111319.49;
    constexpr double kDegToRad        = 3.14159265358979323846 / 180.0;
    return QGeoCoordinate(c.latitude() + (north / kMetersPerDegree),
                          c.longitude() + (east / (kMetersPerDegree * std::cos(c.latitude() * kDegToRad))));
}

} // namespace

CargoComplexItem::CargoComplexItem(PlanMasterController *masterController, bool flyView)
    : ComplexMissionItem(masterController, flyView)
    , _metaDataMap(FactMetaData::createMapFromJsonFile(QStringLiteral(":/json/CargoDelivery.SettingsGroup.json"), this))
    , _routeAltFact     (settingsGroup, _metaDataMap[QStringLiteral("RouteAlt")])
    , _routeSpeedFact   (settingsGroup, _metaDataMap[QStringLiteral("RouteSpeed")])
    , _releaseHeightFact(settingsGroup, _metaDataMap[QStringLiteral("ReleaseHeight")])
    , _winchHeightFact  (settingsGroup, _metaDataMap[QStringLiteral("WinchHeight")])
    , _winchSlackFact   (settingsGroup, _metaDataMap[QStringLiteral("WinchSlack")])
    , _winchRateFact    (settingsGroup, _metaDataMap[QStringLiteral("WinchRate")])
    , _winchHookFact    (settingsGroup, _metaDataMap[QStringLiteral("WinchHook")])
    , _releaseWaitFact  (settingsGroup, _metaDataMap[QStringLiteral("ReleaseWait")])
    , _endActionFact    (settingsGroup, _metaDataMap[QStringLiteral("EndAction")])
    , _vtolHoverFact    (settingsGroup, _metaDataMap[QStringLiteral("VtolHover")])
    , _liftRopeFact     (settingsGroup, _metaDataMap[QStringLiteral("LiftRope")])
    , _liftSpeedFact    (settingsGroup, _metaDataMap[QStringLiteral("LiftSpeed")])
{
    _editorQml = QStringLiteral("qrc:/qml/Iteragri/Cargo/CargoEditor.qml");

    const QList<Fact *> facts = {
        &_routeAltFact, &_routeSpeedFact, &_releaseHeightFact, &_winchHeightFact, &_winchSlackFact,
        &_winchRateFact, &_winchHookFact, &_releaseWaitFact, &_endActionFact, &_vtolHoverFact,
        &_liftRopeFact, &_liftSpeedFact,
    };
    for (Fact *fact : facts) {
        (void) connect(fact, &Fact::valueChanged, this, &CargoComplexItem::_setDirty);
        (void) connect(fact, &Fact::valueChanged, this, &CargoComplexItem::_changed);
    }
    (void) connect(&_routeSpeedFact, &Fact::valueChanged, this, &CargoComplexItem::specifiedFlightSpeedChanged);
    if (_missionController) {
        (void) connect(_missionController, &MissionController::plannedHomePositionChanged, this, &CargoComplexItem::_changed);
    }
    setDirty(false);
}

/*---------------------------------------------------------------------------*/
// Planner input

bool CargoComplexItem::isVtol() const
{
    return _controllerVehicle && _controllerVehicle->vtol();
}

double CargoComplexItem::_altOf(const Point &p) const
{
    return std::isnan(p.alt) ? _routeAltFact.rawValue().toDouble() : p.alt;
}

std::vector<cargo::Stop> CargoComplexItem::_stops() const
{
    std::vector<cargo::Stop> stops;
    for (const Point &p : _points) {
        cargo::Stop s;
        s.action = p.action;
        s.alt    = _altOf(p);
        s.ground = p.ground;
        stops.push_back(s);
    }
    return stops;
}

cargo::Params CargoComplexItem::_params(double altOffset) const
{
    cargo::Params p;
    p.speed           = _routeSpeedFact.rawValue().toDouble();
    p.speedIsAirspeed = _controllerVehicle && (_controllerVehicle->vtol() || _controllerVehicle->fixedWing());
    p.releaseHeight   = _releaseHeightFact.rawValue().toDouble();
    p.winchHeight     = _winchHeightFact.rawValue().toDouble();
    p.winchSlack      = _winchSlackFact.rawValue().toDouble();
    p.winchRate       = _winchRateFact.rawValue().toDouble();
    p.hook            = (_winchHookFact.rawValue().toInt() == 1) ? cargo::Hook::LineGripper : cargo::Hook::SelfRelease;
    p.releaseWait     = _releaseWaitFact.rawValue().toDouble();
    p.end             = returnsHome() ? cargo::EndAction::Return : cargo::EndAction::Finish;
    p.vtolHover       = isVtol() && _vtolHoverFact.rawValue().toBool();
    p.formUp          = formation();
    p.altOffset       = altOffset;
    // the position gain of the winch on the vehicle decides how long the last part of the line takes
    const double posP = CargoManager::vehicleParam(_controllerVehicle, QStringLiteral("WINCH_POS_P"));
    if (std::isfinite(posP)) {
        p.winchPosP = posP;
    }
    return p;
}

bool CargoComplexItem::returnsHome() const
{
    return _endActionFact.rawValue().toInt() == 0;
}

QGeoCoordinate CargoComplexItem::_home() const
{
    return _missionController ? _missionController->plannedHomePosition() : QGeoCoordinate();
}

double CargoComplexItem::_homeAmsl() const
{
    const double alt = _home().altitude();
    return std::isnan(alt) ? 0.0 : alt;
}

QString CargoComplexItem::planErrorAt(double altOffset) const
{
    if ((_team != TeamNone) && !_home().isValid()) {
        return tr("Titik A (lepas landas) belum ada.");
    }
    if (lift()) {
        return _liftError();
    }
    return QString::fromStdString(cargo::validate(_stops(), _params(altOffset)));
}

QString CargoComplexItem::_liftError() const
{
    if (_points.isEmpty()) {
        return tr("Belum ada tujuan: taruh B di peta.");
    }
    if (isVtol()) {
        return tr("Multi-lift hanya untuk multicopter.");
    }
    // the load must hang free of the ground (and of the ground at B) before the route starts
    for (int i = 0; i < _points.count(); ++i) {
        const double least = ropeLengthM() + 3.0 + qMax(0.0, _points[i].ground);
        if (_altOf(_points[i]) < least) {
            return tr("Titik %1: tinggi minimal %2 m (panjang tali + 3 m di atas tanah).").arg(i + 1).arg(qCeil(least));
        }
    }
    return QString();
}

QString CargoComplexItem::planError() const
{
    return planErrorAt(0.0);
}

QStringList CargoComplexItem::planWarnings() const
{
    QStringList list;
    if (lift()) {
        return list;        // CargoLift::uploadWarnings
    }
    for (const std::string &w : cargo::warnings(_stops(), _params())) {
        list << QString::fromStdString(w);
    }
    if (usesAction(static_cast<int>(cargo::Action::Winch))) {
        if (isVtol()) {
            list << tr("ArduPlane (VTOL) tidak punya dukungan winch: perintah winch di misi diabaikan. Pakai Turun lalu lepas atau Mendarat.");
        }
        const double rate = CargoManager::vehicleParam(_controllerVehicle, QStringLiteral("WINCH_RATE_MAX"));
        if (std::isfinite(rate) && (std::fabs(rate - _winchRateFact.rawValue().toDouble()) > 0.01)) {
            list << tr("WINCH_RATE_MAX di drone %1 m/s, di rencana %2 m/s. Samakan, karena FC memakai parameternya dan waktu tunggu bisa salah.")
                        .arg(QLocale().toString(rate, 'f', 2), QLocale().toString(_winchRateFact.rawValue().toDouble(), 'f', 2));
        }
    }
    return list;
}

int CargoComplexItem::deliveryCount() const
{
    return lift() ? (_points.isEmpty() ? 0 : 1) : cargo::deliveryCount(_stops());
}

int CargoComplexItem::missionItemCount() const
{
    return lift() ? pointCount() : static_cast<int>(cargo::buildRoute(_stops(), _params()).size());
}

double CargoComplexItem::complexDistance() const
{
    double d = 0.0;
    for (int i = 1; i < _points.count(); ++i) {
        d += _points[i - 1].coord.distanceTo(_points[i].coord);
    }
    return d;
}

double CargoComplexItem::routeLengthM() const
{
    double d = complexDistance();
    const QGeoCoordinate home = _home();
    if (home.isValid() && !_points.isEmpty()) {
        d += home.distanceTo(_points.first().coord);
        if (returnsHome()) {
            d += home.distanceTo(_points.last().coord);
        }
    }
    return d;
}

double CargoComplexItem::additionalTimeDelay() const
{
    if (lift()) {
        // tension and lift, lower and release, as the script does it (seen in SITL)
        return _points.isEmpty() ? 0.0 : (55.0 + ((_altOf(_points.last()) - ropeLengthM()) / 0.7));
    }
    double t = 0.0;
    const cargo::Params p = _params();
    for (const cargo::Stop &s : _stops()) {
        t += cargo::stopTimeS(s, p);
    }
    return t;
}

double CargoComplexItem::totalTimeSec() const
{
    const double speed = lift() ? liftSpeedMs() : _routeSpeedFact.rawValue().toDouble();
    if (_points.isEmpty() || (speed <= 0.0)) {
        return 0.0;
    }
    double t = (routeLengthM() / speed) + additionalTimeDelay() + (_altOf(_points.first()) / 2.5);
    if (returnsHome()) {
        t += _altOf(_points.last()) / 1.0;   // RTL descent and slow final part
    }
    return t;
}

/*---------------------------------------------------------------------------*/
// Dirty / changes

void CargoComplexItem::setDirty(bool dirty)
{
    if (_dirty != dirty) {
        _dirty = dirty;
        emit dirtyChanged(_dirty);
    }
}

void CargoComplexItem::_setDirty()
{
    setDirty(true);
}

void CargoComplexItem::_edited()
{
    _setDirty();
    _changed();
}

void CargoComplexItem::_changed()
{
    ++_revision;
    emit pointsChanged();
    emit planChanged();
    emit complexDistanceChanged();
    emit greatestDistanceToChanged();
    emit coordinateChanged(coordinate());
    emit entryCoordinateChanged(entryCoordinate());
    emit exitCoordinateChanged(exitCoordinate());
    emit specifiesCoordinateChanged();
    emit lastSequenceNumberChanged(lastSequenceNumber());
    emit readyForSaveStateChanged();
    emit amslEntryAltChanged(amslEntryAlt());
    emit amslExitAltChanged(amslExitAlt());
    emit minAMSLAltitudeChanged();
    emit maxAMSLAltitudeChanged();
    emit additionalTimeDelayChanged();
}

/*---------------------------------------------------------------------------*/
// Points

QVariantMap CargoComplexItem::point(int index) const
{
    if (!_valid(index)) {
        return QVariantMap();
    }
    const Point &p = _points[index];
    return QVariantMap{
        { QStringLiteral("coordinate"),   QVariant::fromValue(p.coord) },
        { QStringLiteral("alt"),          _altOf(p) },
        { QStringLiteral("altDefault"),   std::isnan(p.alt) },
        { QStringLiteral("action"),       static_cast<int>(p.action) },
        { QStringLiteral("ground"),       p.ground },
        { QStringLiteral("groundSource"), p.groundSource },
    };
}

bool CargoComplexItem::usesAction(int action) const
{
    for (const Point &p : _points) {
        if (static_cast<int>(p.action) == action) {
            return true;
        }
    }
    return false;
}

void CargoComplexItem::setSelectedPoint(int index)
{
    if (!_valid(index)) {
        index = -1;
    }
    if (index != _selectedPoint) {
        _selectedPoint = index;
        emit selectedPointChanged(index);
    }
}

void CargoComplexItem::setAddMode(bool on)
{
    if (on != _addMode) {
        _addMode = on;
        emit addModeChanged(on);
    }
}

void CargoComplexItem::setTeam(int team)
{
    if ((team != _team) && (team >= TeamNone) && (team <= TeamLift)) {
        _team = team;
        emit teamChanged();
        _edited();
    }
}

void CargoComplexItem::setRouteMode(int mode)
{
    if (((mode != ModeAB) && (mode != ModeWaypoint)) || (mode == _routeMode)) {
        return;
    }
    _routeMode = mode;
    if ((mode == ModeAB) && !_points.isEmpty()) {
        // keep the destination: the last delivery, else the last point
        Point b = _points.last();
        for (const Point &p : _points) {
            if (cargo::isDelivery(p.action)) {
                b = p;
            }
        }
        if (!cargo::isDelivery(b.action)) {
            b.action = cargo::Action::LowRelease;
        }
        _points = { b };
    }
    setSelectedPoint(_points.isEmpty() ? -1 : 0);
    emit routeModeChanged();
    _edited();
}

void CargoComplexItem::addPoint(const QGeoCoordinate &coordinate)
{
    if (!coordinate.isValid()) {
        return;
    }
    if ((_routeMode == ModeAB) && !_points.isEmpty()) {
        movePoint(0, coordinate);
        setAddMode(false);
        return;
    }
    Point p;
    p.coord  = flat(coordinate);
    p.action = cargo::Action::LowRelease;
    if (!_points.isEmpty()) {
        // the delivery moves along with the end of the route until the user picks actions
        Point &prev = _points.last();
        p.action = prev.action;
        if (deliveryCount() == 1) {
            prev.action = cargo::Action::Pass;
        } else {
            p.action = cargo::Action::Pass;
        }
    }
    _points.append(p);
    setSelectedPoint(static_cast<int>(_points.count()) - 1);
    if (_routeMode == ModeAB) {
        setAddMode(false);
    }
    _edited();
}

void CargoComplexItem::movePoint(int index, const QGeoCoordinate &coordinate)
{
    if (!_valid(index) || !coordinate.isValid()) {
        return;
    }
    Point &p = _points[index];
    p.coord = flat(coordinate);
    if (p.groundSource == QStringLiteral("terrain")) {
        p.ground = 0.0;          // belonged to the old place
        p.groundSource.clear();
    }
    _edited();
}

void CargoComplexItem::removePoint(int index)
{
    if (!_valid(index)) {
        return;
    }
    _points.removeAt(index);
    if (_selectedPoint >= _points.count()) {
        setSelectedPoint(static_cast<int>(_points.count()) - 1);
    }
    _edited();
}

void CargoComplexItem::shiftPoint(int index, int direction)
{
    const int to = index + ((direction < 0) ? -1 : 1);
    if (!_valid(index) || !_valid(to)) {
        return;
    }
    _points.swapItemsAt(index, to);
    setSelectedPoint(to);
    _edited();
}

void CargoComplexItem::clearPoints()
{
    if (!_points.isEmpty()) {
        _points.clear();
        setSelectedPoint(-1);
        _edited();
    }
}

void CargoComplexItem::setPointAction(int index, int action)
{
    if (!_valid(index) || (action < 0) || (action >= cargo::kActionCount)) {
        return;
    }
    _points[index].action = static_cast<cargo::Action>(action);
    _edited();
}

void CargoComplexItem::setPointAlt(int index, double alt)
{
    if (_valid(index)) {
        _points[index].alt = alt;
        _edited();
    }
}

void CargoComplexItem::setPointGround(int index, double ground)
{
    if (_valid(index) && std::isfinite(ground)) {
        _points[index].ground = ground;
        _points[index].groundSource = QStringLiteral("manual");
        _edited();
    }
}

void CargoComplexItem::fetchGround()
{
    const QGeoCoordinate home = _home();
    if (_groundBusy || _points.isEmpty()) {
        return;
    }
    if (!home.isValid()) {
        QGC::showAppMessage(tr("Titik A belum ada: hubungkan drone atau atur titik A dulu."));
        return;
    }
    QList<QGeoCoordinate> coords = { flat(home) };
    for (const Point &p : _points) {
        coords.append(p.coord);
    }
    _groundBusy = true;
    emit groundBusyChanged();

    TerrainAtCoordinateQuery *const query = new TerrainAtCoordinateQuery(true /* autoDelete */);
    (void) connect(query, &TerrainAtCoordinateQuery::terrainDataReceived, this, [this, coords](bool success, const QList<double> &heights) {
        _groundBusy = false;
        emit groundBusyChanged();
        if (!success || (heights.count() != coords.count()) || std::isnan(heights.first())) {
            QGC::showAppMessage(tr("Data terrain tidak tersedia. Isi beda tinggi tanah sendiri."));
            return;
        }
        for (Point &p : _points) {
            const qsizetype i = coords.indexOf(p.coord, 1);   // the point may have moved meanwhile
            if ((i > 0) && !std::isnan(heights[i])) {
                p.ground = std::round((heights[i] - heights.first()) * 10.0) / 10.0;
                p.groundSource = QStringLiteral("terrain");
            }
        }
        _edited();
    });
    query->requestData(coords);
}

void CargoComplexItem::swapAB()
{
    const QGeoCoordinate home = _home();
    if ((_routeMode != ModeAB) || _points.isEmpty() || !home.isValid() || !_missionController) {
        return;
    }
    const QGeoCoordinate b = _points.first().coord;
    _points[0].coord  = flat(home);
    _points[0].ground = -_points[0].ground;
    _missionController->setHomePosition(b);
    _edited();
}

/*---------------------------------------------------------------------------*/
// Map / heights

QVariantList CargoComplexItem::routePath() const
{
    QVariantList list;
    const QGeoCoordinate home = _home();
    if (home.isValid() && !_points.isEmpty()) {
        list.append(QVariant::fromValue(flat(home)));
    }
    for (const Point &p : _points) {
        list.append(QVariant::fromValue(p.coord));
    }
    return list;
}

QGeoCoordinate CargoComplexItem::coordinate() const
{
    return _points.isEmpty() ? QGeoCoordinate() : _points.first().coord;
}

QGeoCoordinate CargoComplexItem::exitCoordinate() const
{
    return _points.isEmpty() ? QGeoCoordinate() : _points.last().coord;
}

double CargoComplexItem::amslEntryAlt() const
{
    return _homeAmsl() + (_points.isEmpty() ? _routeAltFact.rawValue().toDouble() : _altOf(_points.first()));
}

double CargoComplexItem::amslExitAlt() const
{
    return _homeAmsl() + (_points.isEmpty() ? _routeAltFact.rawValue().toDouble() : _altOf(_points.last()));
}

double CargoComplexItem::minAMSLAltitude() const
{
    double v = amslEntryAlt();
    if (lift()) {
        return _points.isEmpty() ? v : qMin(v, _homeAmsl() + _points.last().ground);
    }
    const cargo::Params prm = _params();
    for (const Point &p : _points) {
        double low = _altOf(p);
        switch (p.action) {
        case cargo::Action::LowRelease: low = p.ground + prm.releaseHeight; break;
        case cargo::Action::Winch:      low = p.ground + prm.winchHeight;   break;
        case cargo::Action::Land:       low = p.ground;                     break;
        default:                                                            break;
        }
        v = qMin(v, _homeAmsl() + low);
    }
    return v;
}

double CargoComplexItem::maxAMSLAltitude() const
{
    double v = amslEntryAlt();
    for (const Point &p : _points) {
        v = qMax(v, _homeAmsl() + _altOf(p));
    }
    return v;
}

int CargoComplexItem::lastSequenceNumber() const
{
    const int count = missionItemCount();
    return (count > 0) ? (_sequenceNumber + count - 1) : _sequenceNumber;
}

VisualMissionItem::ReadyForSaveState CargoComplexItem::readyForSaveState() const
{
    return planError().isEmpty() ? ReadyForSave : NotReadyForSaveData;
}

double CargoComplexItem::greatestDistanceTo(const QGeoCoordinate &other) const
{
    double d = 0.0;
    for (const Point &p : _points) {
        d = qMax(d, p.coord.distanceTo(other));
    }
    return d;
}

void CargoComplexItem::setSequenceNumber(int sequenceNumber)
{
    if (_sequenceNumber != sequenceNumber) {
        _sequenceNumber = sequenceNumber;
        emit sequenceNumberChanged(sequenceNumber);
        emit lastSequenceNumberChanged(lastSequenceNumber());
    }
}

void CargoComplexItem::setCoordinate(const QGeoCoordinate &coord)
{
    // MissionController calls this with the map centre after creating the item: points are only
    // placed by the user
    Q_UNUSED(coord);
}

void CargoComplexItem::applyNewAltitude(double newAltitude)
{
    _routeAltFact.setRawValue(newAltitude);
}

/*---------------------------------------------------------------------------*/
// Mission items

void CargoComplexItem::appendMissionItems(QList<MissionItem *> &items, QObject *missionItemParent)
{
    _append(items, missionItemParent, 0.0, 0.0, 0.0);
}

void CargoComplexItem::appendFormationItems(QList<MissionItem *> &items, QObject *missionItemParent,
                                            double north, double east, double altOffset)
{
    _append(items, missionItemParent, north, east, altOffset);
}

void CargoComplexItem::_append(QList<MissionItem *> &items, QObject *parent, double north, double east, double altOffset)
{
    if (lift()) {
        // only the places: the script on the leader reads them, the mission is never flown in AUTO
        int n = _sequenceNumber;
        for (const Point &p : _points) {
            items.append(new MissionItem(n++, MAV_CMD_NAV_WAYPOINT, MAV_FRAME_GLOBAL_RELATIVE_ALT, 0, 0, 0, kNaN,
                                         p.coord.latitude(), p.coord.longitude(), _altOf(p), true, false, parent));
        }
        return;
    }
    const std::vector<cargo::Command> cmds = cargo::buildRoute(_stops(), _params(altOffset));
    if (cmds.empty()) {
        qCWarning(CargoComplexItemLog) << "no mission items:" << planErrorAt(altOffset);
        return;
    }
    const QGeoCoordinate home = _home();
    int seq = _sequenceNumber;

    for (const cargo::Command &c : cmds) {
        QGeoCoordinate pos;
        if (c.stop == cargo::kAtHome) {
            pos = moved(flat(home), north, east);
        } else if (_valid(c.stop)) {
            pos = moved(_points[c.stop].coord, north, east);
        }
        MAV_CMD command = MAV_CMD_NAV_WAYPOINT;
        double p4 = c.p4;
        switch (c.type) {
        case cargo::CommandType::ChangeSpeed:     command = MAV_CMD_DO_CHANGE_SPEED;            break;
        case cargo::CommandType::Waypoint:        command = MAV_CMD_NAV_WAYPOINT;      p4 = kNaN; break;
        case cargo::CommandType::LoiterTime:      command = MAV_CMD_NAV_LOITER_TIME;            break;
        case cargo::CommandType::LoiterUnlimited: command = MAV_CMD_NAV_LOITER_UNLIM;           break;
        case cargo::CommandType::PayloadPlace:    command = MAV_CMD_NAV_PAYLOAD_PLACE;          break;
        case cargo::CommandType::Land:            command = MAV_CMD_NAV_LAND;                   break;
        case cargo::CommandType::ReturnToLaunch:  command = MAV_CMD_NAV_RETURN_TO_LAUNCH;       break;
        case cargo::CommandType::Winch:           command = MAV_CMD_DO_WINCH;                   break;
        case cargo::CommandType::Gripper:         command = MAV_CMD_DO_GRIPPER;                 break;
        case cargo::CommandType::VtolTransition:  command = MAV_CMD_DO_VTOL_TRANSITION;         break;
        }
        const double p3 = (c.type == cargo::CommandType::ChangeSpeed) ? -1.0 : c.p3;
        items.append(pos.isValid()
                     ? new MissionItem(seq, command, MAV_FRAME_GLOBAL_RELATIVE_ALT, c.p1, c.p2, p3, p4,
                                       pos.latitude(), pos.longitude(), c.alt, true, false, parent)
                     : new MissionItem(seq, command, MAV_FRAME_MISSION, c.p1, c.p2, p3, p4,
                                       0, 0, 0, true, false, parent));
        ++seq;
    }
}

/*---------------------------------------------------------------------------*/
// Save / load

void CargoComplexItem::save(QJsonArray &missionItems)
{
    QJsonObject o;
    o[JsonParsing::jsonVersionKey]                = kPlanVersion;
    o[VisualMissionItem::jsonTypeKey]             = VisualMissionItem::jsonTypeComplexItemValue;
    o[ComplexMissionItem::jsonComplexItemTypeKey] = jsonComplexItemTypeValue;
    o[kModeKey]      = _routeMode;
    o[kTeamKey]      = _team;
    const QList<SettingsFact *> facts = {
        &_routeAltFact, &_routeSpeedFact, &_releaseHeightFact, &_winchHeightFact, &_winchSlackFact,
        &_winchRateFact, &_winchHookFact, &_releaseWaitFact, &_endActionFact, &_vtolHoverFact,
        &_liftRopeFact, &_liftSpeedFact,
    };
    for (const SettingsFact *fact : facts) {
        o[fact->name()] = fact->rawValue().toDouble();
    }
    QJsonArray points;
    for (const Point &p : _points) {
        // [lat, lon, action, alt or null (follows RouteAlt), ground, ground source]
        points.append(QJsonArray{ p.coord.latitude(), p.coord.longitude(), static_cast<int>(p.action),
                                  std::isnan(p.alt) ? QJsonValue() : QJsonValue(p.alt), p.ground, p.groundSource });
    }
    o[kPointsKey] = points;
    missionItems.append(o);
}

bool CargoComplexItem::load(const QJsonObject &complexObject, int sequenceNumber, QString &errorString)
{
    const QList<JsonParsing::KeyValidateInfo> keyInfoList = {
        { JsonParsing::jsonVersionKey,                QJsonValue::Double, true },
        { VisualMissionItem::jsonTypeKey,             QJsonValue::String, true },
        { ComplexMissionItem::jsonComplexItemTypeKey, QJsonValue::String, true },
        { "points",                                   QJsonValue::Array,  true },
    };
    if (!JsonParsing::validateKeys(complexObject, keyInfoList, errorString)) {
        return false;
    }
    if ((complexObject[VisualMissionItem::jsonTypeKey].toString() != VisualMissionItem::jsonTypeComplexItemValue)
        || (complexObject[ComplexMissionItem::jsonComplexItemTypeKey].toString() != jsonComplexItemTypeValue)) {
        errorString = tr("%1 does not support loading this complex mission item type").arg(qgcApp()->applicationName());
        return false;
    }
    if (complexObject[JsonParsing::jsonVersionKey].toInt() != kPlanVersion) {
        errorString = tr("Versi rencana cargo %1 tidak didukung").arg(complexObject[JsonParsing::jsonVersionKey].toInt());
        return false;
    }

    setSequenceNumber(sequenceNumber);
    const QList<SettingsFact *> facts = {
        &_routeAltFact, &_routeSpeedFact, &_releaseHeightFact, &_winchHeightFact, &_winchSlackFact,
        &_winchRateFact, &_winchHookFact, &_releaseWaitFact, &_endActionFact, &_vtolHoverFact,
        &_liftRopeFact, &_liftSpeedFact,
    };
    for (SettingsFact *fact : facts) {
        if (complexObject.contains(fact->name())) {
            fact->setRawValue(complexObject[fact->name()].toDouble());
        }
    }
    _routeMode = (complexObject[kModeKey].toInt(ModeWaypoint) == ModeAB) ? ModeAB : ModeWaypoint;
    _team = qBound(static_cast<int>(TeamNone),
                   complexObject[kTeamKey].toInt(complexObject[kFormationKey].toBool(false) ? TeamFormation : TeamNone),
                   static_cast<int>(TeamLift));

    _points.clear();
    for (const QJsonValue &v : complexObject[kPointsKey].toArray()) {
        const QJsonArray a = v.toArray();
        Point p;
        p.coord = QGeoCoordinate(a.at(0).toDouble(kNaN), a.at(1).toDouble(kNaN));
        const int action = a.at(2).toInt(-1);
        if (!p.coord.isValid() || (action < 0) || (action >= cargo::kActionCount)) {
            errorString = tr("Titik %1 di rencana cargo tidak valid").arg(_points.count() + 1);
            return false;
        }
        p.action       = static_cast<cargo::Action>(action);
        p.alt          = a.at(3).toDouble(kNaN);
        p.ground       = a.at(4).toDouble(0.0);
        p.groundSource = a.at(5).toString();
        _points.append(p);
    }
    if ((_routeMode == ModeAB) && (_points.count() > 1)) {
        _routeMode = ModeWaypoint;
    }
    setSelectedPoint(-1);
    emit routeModeChanged();
    emit teamChanged();
    _changed();
    setDirty(false);
    return true;
}
