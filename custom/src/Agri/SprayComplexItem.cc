#include "SprayComplexItem.h"

#include "AgriProtocol.h"

#include "GeoFenceController.h"
#include "JsonParsing.h"
#include "MissionController.h"
#include "MissionFlightStatus.h"
#include "NoFlyRules.h"
#include "PlanMasterController.h"
#include "QGCApplication.h"
#include "QGCGeo.h"
#include "QGCFencePolygon.h"
#include "QGCLoggingCategory.h"
#include "QmlObjectListModel.h"

#include <QtCore/QJsonArray>
#include <QtCore/QJsonObject>
#include <QtCore/QVariantMap>

#include <cmath>

QGC_LOGGING_CATEGORY(SprayComplexItemLog, "Custom.Agri.SprayComplexItem")

namespace {
constexpr int kRecalcDelayMs = 150;   // debounce while the user drags polygon vertices
constexpr int kFenceSyncDelayMs = 400; // geofence follows the zones once a drag settles
constexpr double kSurfaceTolM = 0.25;     // "Ikuti track": straight legs stay this close to the surface
constexpr size_t kMaxSurfacePoints = 250; // waypoints the surface may add before the tolerance is raised
constexpr double kGroundClearanceM = 3.0;   // "Ikuti track": point saved on the ground -> fly this much above it
constexpr double kDefaultSprayHeightM = 3.0;   // spray height of the other altitude modes
constexpr double kMinSprayHeightM = 0.5;    // below this only "Ikuti track" (0 = the drone's saved heights)
constexpr double kHomeMismatchM = 15.0;      // home moved further than this since the track: warn
constexpr double kHomeMismatchAltM = 3.0;

nofly::Ring toRing(const QList<QGeoCoordinate> &coords)
{
    nofly::Ring ring;
    for (const QGeoCoordinate &c : coords) {
        ring.push_back({ c.latitude(), c.longitude() });
    }
    return ring;
}
}

SprayComplexItem::SprayComplexItem(PlanMasterController *masterController, bool flyView, const QString &kmlOrShpFile)
    : ComplexMissionItem(masterController, flyView)
    , _obstacles(new QmlObjectListModel(this))
    , _metaDataMap(FactMetaData::createMapFromJsonFile(QStringLiteral(":/json/AgriSpray.SettingsGroup.json"), this))
    , _swathWidthFact    (settingsGroup, _metaDataMap[QStringLiteral("SwathWidth")])
    , _laneAngleFact     (settingsGroup, _metaDataMap[QStringLiteral("LaneAngle")])
    , _sprayHeightFact   (settingsGroup, _metaDataMap[QStringLiteral("SprayHeight")])
    , _altitudeModeFact  (settingsGroup, _metaDataMap[QStringLiteral("AltitudeMode")])
    , _spraySpeedFact    (settingsGroup, _metaDataMap[QStringLiteral("SpraySpeed")])
    , _doseRateFact      (settingsGroup, _metaDataMap[QStringLiteral("DoseRate")])
    , _tankCapacityFact  (settingsGroup, _metaDataMap[QStringLiteral("TankCapacity")])
    , _edgeMarginFact    (settingsGroup, _metaDataMap[QStringLiteral("EdgeMargin")])
    , _obstacleMarginFact(settingsGroup, _metaDataMap[QStringLiteral("ObstacleMargin")])
    , _minSegmentFact    (settingsGroup, _metaDataMap[QStringLiteral("MinSegment")])
    , _radarMinFact      (settingsGroup, _metaDataMap[QStringLiteral("RadarMin")])
{
    _editorQml = QStringLiteral("qrc:/qml/Agri/Plan/SprayEditor.qml");

    _recalcTimer.setSingleShot(true);
    _recalcTimer.setInterval(kRecalcDelayMs);
    (void) connect(&_recalcTimer, &QTimer::timeout, this, &SprayComplexItem::_recalcNow);
    _fenceSyncTimer.setSingleShot(true);
    _fenceSyncTimer.setInterval(kFenceSyncDelayMs);
    (void) connect(&_fenceSyncTimer, &QTimer::timeout, this, &SprayComplexItem::_syncNoFlyFence);

    const QList<Fact *> facts = {
        &_swathWidthFact, &_laneAngleFact, &_sprayHeightFact, &_altitudeModeFact, &_spraySpeedFact,
        &_doseRateFact, &_tankCapacityFact, &_edgeMarginFact, &_obstacleMarginFact, &_minSegmentFact,
        &_radarMinFact,
    };
    for (Fact *fact : facts) {
        (void) connect(fact, &Fact::valueChanged, this, &SprayComplexItem::_setDirty);
        (void) connect(fact, &Fact::valueChanged, this, &SprayComplexItem::_scheduleRecalc);
    }
    (void) connect(&_sprayHeightFact, &Fact::valueChanged, this, [this]() {
        if (!_elevation.isEmpty()) {
            emit elevationChanged();   // flight heights at the saved points
        }
        emit amslEntryAltChanged(amslEntryAlt());
        emit amslExitAltChanged(amslExitAlt());
        emit minAMSLAltitudeChanged();
        emit maxAMSLAltitudeChanged();
    });
    (void) connect(&_spraySpeedFact, &Fact::valueChanged, this, &SprayComplexItem::specifiedFlightSpeedChanged);

    (void) connect(&_fieldPolygon, &QGCMapPolygon::pathChanged, this, &SprayComplexItem::_setDirty);
    (void) connect(&_fieldPolygon, &QGCMapPolygon::pathChanged, this, &SprayComplexItem::_scheduleRecalc);

    if (_missionController) {
        (void) connect(_missionController, &MissionController::plannedHomePositionChanged, this, &SprayComplexItem::_scheduleRecalc);
    }

    if (!kmlOrShpFile.isEmpty()) {
        (void) _fieldPolygon.loadKMLOrSHPFile(kmlOrShpFile);
        _fieldPolygon.setDirty(false);
    }

    setDirty(false);
}

SprayComplexItem::~SprayComplexItem()
{
    _obstacles->clearAndDeleteContents();
}

/*---------------------------------------------------------------------------*/
// Dirty / recalculation

void SprayComplexItem::setDirty(bool dirty)
{
    if (_dirty != dirty) {
        _dirty = dirty;
        emit dirtyChanged(_dirty);
    }
}

void SprayComplexItem::_setDirty()
{
    setDirty(true);
}

void SprayComplexItem::_scheduleRecalc()
{
    _planStale = true;
    _recalcTimer.start();
}

void SprayComplexItem::_recalcNow()
{
    _recalcTimer.stop();
    _computePlan();

    emit planChanged();
    emit complexDistanceChanged();
    emit greatestDistanceToChanged();
    emit coordinateChanged(coordinate());
    emit exitCoordinateChanged(exitCoordinate());
    emit specifiesCoordinateChanged();
    emit lastSequenceNumberChanged(lastSequenceNumber());
    emit readyForSaveStateChanged();
}

void SprayComplexItem::_ensurePlan() const
{
    if (_planStale) {
        _computePlan();
    }
}

QGeoCoordinate SprayComplexItem::_origin() const
{
    return (_fieldPolygon.count() > 0) ? _fieldPolygon.vertexCoordinate(0) : QGeoCoordinate();
}

agri::Vec2 SprayComplexItem::_toLocal(const QGeoCoordinate &coord) const
{
    double north = 0.0;
    double east  = 0.0;
    double down  = 0.0;
    QGeoCoordinate c(coord.latitude(), coord.longitude());   // 2D: ignore altitude
    QGCGeo::convertGeoToNed(c, QGeoCoordinate(_planOrigin.latitude(), _planOrigin.longitude()), north, east, down);
    return {east, north};
}

QGeoCoordinate SprayComplexItem::_toGeo(const agri::Vec2 &v) const
{
    QGeoCoordinate coord;
    QGCGeo::convertNedToGeo(v.y, v.x, 0.0, QGeoCoordinate(_planOrigin.latitude(), _planOrigin.longitude()), coord);
    return QGeoCoordinate(coord.latitude(), coord.longitude());
}

void SprayComplexItem::_computePlan() const
{
    _planStale = false;
    _plan = agri::SprayPlan();
    _commands.clear();
    _planOrigin = _origin();

    if (!_fieldPolygon.isValid()) {
        _plan.error = agri::PlanError::FieldInvalid;
        return;
    }

    agri::Ring field;
    for (const QGeoCoordinate &c : _fieldPolygon.coordinateList()) {
        field.push_back(_toLocal(c));
    }

    std::vector<agri::Ring> obstacles;
    for (int i = 0; i < _obstacles->count(); ++i) {
        const QGCMapPolygon *poly = _obstacles->value<QGCMapPolygon *>(i);
        if (!poly || !poly->isValid()) {
            continue;
        }
        agri::Ring ring;
        for (const QGeoCoordinate &c : poly->coordinateList()) {
            ring.push_back(_toLocal(c));
        }
        obstacles.push_back(std::move(ring));
    }

    agri::SprayParams prm;
    prm.swathWidth     = _swathWidthFact.rawValue().toDouble();
    prm.laneBearingDeg = _laneAngleFact.rawValue().toDouble();
    prm.edgeMargin     = _edgeMarginFact.rawValue().toDouble();
    prm.obstacleMargin = _obstacleMarginFact.rawValue().toDouble();
    prm.minSegment     = _minSegmentFact.rawValue().toDouble();
    prm.speed          = _spraySpeedFact.rawValue().toDouble();
    prm.transitSpeed   = prm.speed;
    prm.doseLPerHa     = _doseRateFact.rawValue().toDouble();
    prm.tankLiters     = _tankCapacityFact.rawValue().toDouble();

    // Start the route at the corner nearest to the planned home / launch point
    if (_missionController) {
        const QGeoCoordinate home = _missionController->plannedHomePosition();
        if (home.isValid()) {
            prm.hasEntryHint = true;
            prm.entryHint    = _toLocal(home);
        }
    }

    _plan = agri::planSpray(field, obstacles, prm);

    // "Ikuti track": heights from the saved points, linear between them (triangles); a lane gets
    // a waypoint where it passes into a triangle with another slope (multi-plane)
    _surface = agri::SurfaceModel();
    _trackError.clear();
    _surfaceTolUsed = kSurfaceTolM;
    if (followTrack()) {
        if (_elevation.isEmpty()) {
            _trackError = tr("Acuan Ikuti track: belum ada titik ketinggian. Rekam batas lahan dengan Track "
                             "(drone dibawa ke tiap sudut), atau pilih acuan lain.");
        } else {
            std::vector<agri::ElevationSample> samples;
            for (const ElevationPoint &e : _elevation) {
                samples.push_back({ _toLocal(e.coord), _surfaceOf(e) });
            }
            _surface = agri::SurfaceModel(std::move(samples));
            if (_plan.error == agri::PlanError::None) {
                _plan.path = agri::densifyForSurfaceBudget(_plan.path, _surface, kSurfaceTolM,
                                                           kMaxSurfacePoints, &_surfaceTolUsed);
            }
        }
    } else if (_sprayHeightFact.rawValue().toDouble() < kMinSprayHeightM) {
        _trackError = tr("Tinggi semprot minimal %1 m untuk acuan ini (0 m hanya untuk Ikuti track).")
                          .arg(kMinSprayHeightM, 0, 'f', 1);
    }
    if (_trackError.isEmpty()) {
        _commands = agri::buildMissionCommands(_plan);
    }
    if (_plan.error != agri::PlanError::None) {
        qCDebug(SprayComplexItemLog) << "plan error" << QString::fromStdString(agri::planErrorText(_plan.error));
    }
}

/*---------------------------------------------------------------------------*/
// Obstacles

void SprayComplexItem::_connectObstacle(QGCMapPolygon *polygon)
{
    (void) connect(polygon, &QGCMapPolygon::pathChanged, this, &SprayComplexItem::_setDirty);
    (void) connect(polygon, &QGCMapPolygon::pathChanged, this, &SprayComplexItem::_scheduleRecalc);
    (void) connect(polygon, &QGCMapPolygon::pathChanged, this, &SprayComplexItem::_scheduleFenceSync);
}

void SprayComplexItem::_scheduleFenceSync()
{
    if (!_flyView) {
        _fenceSyncTimer.start();
    }
}

void SprayComplexItem::_syncNoFlyFence()
{
    if (_flyView || !_masterController) {
        return;
    }
    GeoFenceController *const geoFence = _masterController->geoFenceController();
    QmlObjectListModel *const polygons = geoFence->polygons();

    std::vector<nofly::FencePolygon> fence;
    for (int i = 0; i < polygons->count(); ++i) {
        const QGCFencePolygon *const p = polygons->value<QGCFencePolygon *>(i);
        fence.push_back({ p ? p->inclusion() : true, p ? toRing(p->coordinateList()) : nofly::Ring() });
    }
    std::vector<nofly::Ring> previous;
    for (const QList<QGeoCoordinate> &coords : std::as_const(_fenceMirror)) {
        previous.push_back(toRing(coords));
    }
    QList<QList<QGeoCoordinate>> zones;
    std::vector<nofly::Ring> zoneRings;
    for (int i = 0; i < _obstacles->count(); ++i) {
        const QGCMapPolygon *const poly = _obstacles->value<QGCMapPolygon *>(i);
        if (poly && poly->isValid()) {
            zones.append(poly->coordinateList());
            zoneRings.push_back(toRing(zones.last()));
        }
    }

    const nofly::FenceSync sync = nofly::planFenceSync(fence, previous, zoneRings);
    _fenceMirror = zones;
    if (sync.empty()) {
        return;
    }
    for (auto it = sync.removeIndices.crbegin(); it != sync.removeIndices.crend(); ++it) {
        geoFence->deletePolygon(*it);
    }
    for (const nofly::Ring &ring : sync.add) {
        QGCFencePolygon *const polygon = new QGCFencePolygon(false /* exclusion */, geoFence);
        for (const nofly::LatLon &p : ring) {
            polygon->appendVertex(QGeoCoordinate(p.lat, p.lon));
        }
        polygons->append(polygon);
    }
    qCDebug(SprayComplexItemLog) << "no-fly zones -> geofence: removed" << sync.removeIndices.size() << "added" << sync.add.size();
}

void SprayComplexItem::addObstacle(const QGeoCoordinate &center, double sideMeters)
{
    if (!center.isValid()) {
        return;
    }
    const double half = qMax(1.0, sideMeters) / 2.0;
    const double diag = half * std::sqrt(2.0);
    QGCMapPolygon *const polygon = new QGCMapPolygon(this);
    polygon->appendVertex(center.atDistanceAndAzimuth(diag, 315));
    polygon->appendVertex(center.atDistanceAndAzimuth(diag, 45));
    polygon->appendVertex(center.atDistanceAndAzimuth(diag, 135));
    polygon->appendVertex(center.atDistanceAndAzimuth(diag, 225));
    polygon->setDirty(false);
    _connectObstacle(polygon);
    _obstacles->append(polygon);
    setSelectedObstacle(_obstacles->count() - 1);
    _setDirty();
    _scheduleRecalc();
    _scheduleFenceSync();
}

void SprayComplexItem::removeObstacle(int index)
{
    if ((index < 0) || (index >= _obstacles->count())) {
        return;
    }
    QObject *const obj = _obstacles->removeAt(index);
    if (obj) {
        obj->deleteLater();
    }
    if (_selectedObstacle >= _obstacles->count()) {
        setSelectedObstacle(-1);
    } else {
        _updateInteractivity();
    }
    _setDirty();
    _scheduleRecalc();
    _scheduleFenceSync();
}

void SprayComplexItem::setSelectedObstacle(int index)
{
    if ((index < -1) || (index >= _obstacles->count())) {
        index = -1;
    }
    if (index != _selectedObstacle) {
        _selectedObstacle = index;
        _updateInteractivity();
        emit selectedObstacleChanged(index);
    }
}

void SprayComplexItem::_updateInteractivity()
{
    _fieldPolygon.setInteractive(_selectedObstacle < 0);
    for (int i = 0; i < _obstacles->count(); ++i) {
        QGCMapPolygon *poly = _obstacles->value<QGCMapPolygon *>(i);
        if (poly) {
            poly->setInteractive(i == _selectedObstacle);
        }
    }
}

void SprayComplexItem::autoLaneAngle()
{
    if (!_fieldPolygon.isValid()) {
        return;
    }
    _planOrigin = _origin();
    agri::Ring field;
    for (const QGeoCoordinate &c : _fieldPolygon.coordinateList()) {
        field.push_back(_toLocal(c));
    }
    _laneAngleFact.setRawValue(std::round(agri::bestLaneBearing(field) * 10.0) / 10.0);
}

/*---------------------------------------------------------------------------*/
// Route visuals and summary

QVariantList SprayComplexItem::routePath() const
{
    _ensurePlan();
    QVariantList list;
    for (const agri::PathPoint &pp : _plan.path) {
        list.append(QVariant::fromValue(_toGeo(pp.p)));
    }
    return list;
}

QVariantList SprayComplexItem::sprayLegs() const
{
    _ensurePlan();
    QVariantList legs;
    for (size_t i = 0; i + 1 < _plan.path.size(); ++i) {
        if (_plan.path[i].sprayToNext) {
            QVariantList leg;
            leg.append(QVariant::fromValue(_toGeo(_plan.path[i].p)));
            leg.append(QVariant::fromValue(_toGeo(_plan.path[i + 1].p)));
            legs.append(QVariant(leg));
        }
    }
    return legs;
}

QVariantList SprayComplexItem::refillPoints() const
{
    _ensurePlan();
    QVariantList list;
    for (const agri::Vec2 &p : _plan.refillPoints) {
        list.append(QVariant::fromValue(_toGeo(p)));
    }
    return list;
}

QString SprayComplexItem::planError() const
{
    _ensurePlan();
    if (!_fieldPolygon.isValid()) {
        return QString();   // the editor shows the "draw the field" hint instead
    }
    if (!_trackError.isEmpty()) {
        return _trackError;
    }
    return QString::fromStdString(agri::planErrorText(_plan.error));
}

/*---------------------------------------------------------------------------*/
// Track altitude (sloped fields)

double SprayComplexItem::_waypointAlt(const agri::Vec2 &p) const
{
    const double height = _sprayHeightFact.rawValue().toDouble();
    return (followTrack() && _surface.valid()) ? _surface.at(p) + height : height;
}

QVariantList SprayComplexItem::elevationPoints() const
{
    QVariantList list;
    const double height = _sprayHeightFact.rawValue().toDouble();
    for (const ElevationPoint &e : _elevation) {
        QVariantMap m;
        m[QStringLiteral("coordinate")] = QVariant::fromValue(e.coord);
        m[QStringLiteral("surface")]    = e.base;
        m[QStringLiteral("alt")]        = e.base + height;   // flight height at the point, relative home
        m[QStringLiteral("relAlt")]     = e.relAlt;
        m[QStringLiteral("agl")]        = e.agl;
        m[QStringLiteral("flying")]     = e.flying;
        m[QStringLiteral("basis")]      = e.flying ? QStringLiteral("terbang") : QStringLiteral("darat");
        list.append(m);
    }
    return list;
}

int SprayComplexItem::groundPointCount() const
{
    int n = 0;
    for (const ElevationPoint &e : _elevation) {
        n += e.flying ? 0 : 1;
    }
    return n;
}

void SprayComplexItem::setRadarGuard(bool on)
{
    if (on == _radarGuard) {
        return;
    }
    _radarGuard = on;
    emit radarGuardChanged();
    _setDirty();
    _scheduleRecalc();
}

bool SprayComplexItem::_radarMarker() const
{
    return followTrack() && _trackError.isEmpty() && !_commands.empty();
}

void SprayComplexItem::selectAltitudeMode(int mode)
{
    const int old = _altitudeModeFact.rawValue().toInt();
    if (mode == old) {
        return;
    }
    _altitudeModeFact.setRawValue(mode);
    if (mode == AltitudeTrack) {
        _sprayHeightFact.setRawValue(0.0);
    } else if (old == AltitudeTrack) {
        _sprayHeightFact.setRawValue(kDefaultSprayHeightM);
    }
}

namespace {
agri::SurfaceModel surfaceOf(const QList<QGeoCoordinate> &coords, const QList<double> &heights)
{
    std::vector<agri::ElevationSample> samples;
    for (int i = 0; i < coords.count(); ++i) {
        double north = 0.0, east = 0.0, down = 0.0;
        QGCGeo::convertGeoToNed(QGeoCoordinate(coords[i].latitude(), coords[i].longitude()),
                                QGeoCoordinate(coords[0].latitude(), coords[0].longitude()), north, east, down);
        samples.push_back({ { east, north }, heights[i] });
    }
    return agri::SurfaceModel(std::move(samples));
}
}

double SprayComplexItem::surfaceSlopeDeg() const
{
    QList<QGeoCoordinate> coords;
    QList<double> heights;
    for (const ElevationPoint &e : _elevation) {
        coords.append(e.coord);
        heights.append(_surfaceOf(e));
    }
    return coords.isEmpty() ? 0.0 : surfaceOf(coords, heights).slopeDeg();
}

double SprayComplexItem::surfaceMin() const
{
    double v = _elevation.isEmpty() ? 0.0 : _surfaceOf(_elevation.first());
    for (const ElevationPoint &e : _elevation) {
        v = qMin(v, _surfaceOf(e));
    }
    return v;
}

double SprayComplexItem::surfaceMax() const
{
    double v = _elevation.isEmpty() ? 0.0 : _surfaceOf(_elevation.first());
    for (const ElevationPoint &e : _elevation) {
        v = qMax(v, _surfaceOf(e));
    }
    return v;
}

int SprayComplexItem::setTrackElevation(const QVariantList &points, const QGeoCoordinate &home, bool append)
{
    // Added points: their heights are relative to the home of now, the old ones to the home of
    // the first track. Same home altitude: no change.
    const bool   adding = append && !_elevation.isEmpty();
    double       shift  = 0.0;
    if (adding && _trackHome.isValid() && home.isValid()
            && !std::isnan(_trackHome.altitude()) && !std::isnan(home.altitude())) {
        shift = home.altitude() - _trackHome.altitude();
    }

    QList<ElevationPoint> list = adding ? _elevation : QList<ElevationPoint>();
    int taken = 0;
    for (const QVariant &v : points) {
        const QVariantMap m = v.toMap();
        ElevationPoint e;
        // lat / lon as plain numbers (QML side); "coordinate" kept for older callers
        bool okLat = false;
        bool okLon = false;
        const double lat = m.value(QStringLiteral("lat")).toDouble(&okLat);
        const double lon = m.value(QStringLiteral("lon")).toDouble(&okLon);
        if (okLat && okLon) {
            e.coord = QGeoCoordinate(lat, lon);
        } else {
            const QGeoCoordinate c = m.value(QStringLiteral("coordinate")).value<QGeoCoordinate>();
            e.coord = QGeoCoordinate(c.latitude(), c.longitude());
        }
        bool ok = false;
        e.relAlt = m.value(QStringLiteral("relAlt")).toDouble(&ok);
        if (!e.coord.isValid() || !ok || !std::isfinite(e.relAlt)) {
            continue;
        }
        const double agl = m.value(QStringLiteral("agl"), -1.0).toDouble();
        e.agl    = (std::isfinite(agl) && (agl >= 0.0)) ? agl : -1.0;
        e.flying = m.value(QStringLiteral("flying")).toBool();
        // flown over: the drone's height there is the route height; carried on the ground: above it
        e.base   = e.relAlt + (e.flying ? 0.0 : kGroundClearanceM) + shift;
        list.append(e);
        taken++;
    }
    qCDebug(SprayComplexItemLog) << "setTrackElevation" << points.count() << "given," << taken << "taken, append" << append;
    if (taken == 0) {
        return 0;
    }
    _elevation = list;
    if (!adding || !_trackHome.isValid()) {
        _trackHome = home;
    }
    selectAltitudeMode(AltitudeTrack);
    emit elevationChanged();
    _setDirty();
    _scheduleRecalc();
    return taken;
}

void SprayComplexItem::setPendingElevationCount(int count)
{
    count = qMax(-1, count);
    if (count != _pendingElevation) {
        _pendingElevation = count;
        emit pendingElevationChanged();
    }
}

void SprayComplexItem::clearElevation()
{
    if (_elevation.isEmpty()) {
        return;
    }
    _elevation.clear();
    _trackHome = QGeoCoordinate();
    if (followTrack()) {
        _altitudeModeFact.setRawValue(AltitudeRelative);
    }
    emit elevationChanged();
    _setDirty();
    _scheduleRecalc();
}

QString SprayComplexItem::homeMismatch(const QGeoCoordinate &vehicleHome) const
{
    if (_elevation.isEmpty() || !_trackHome.isValid() || !vehicleHome.isValid()) {
        return QString();
    }
    const double d = QGeoCoordinate(_trackHome.latitude(), _trackHome.longitude())
                         .distanceTo(QGeoCoordinate(vehicleHome.latitude(), vehicleHome.longitude()));
    const bool haveAlt = !std::isnan(_trackHome.altitude()) && !std::isnan(vehicleHome.altitude());
    const double dAlt = haveAlt ? vehicleHome.altitude() - _trackHome.altitude() : 0.0;
    if ((d <= kHomeMismatchM) && (std::fabs(dAlt) <= kHomeMismatchAltM)) {
        return QString();
    }
    QString text = tr("Home drone sekarang %1 m dari home saat Track").arg(QString::number(d, 'f', 0));
    if (haveAlt) {
        text += tr(" (beda tinggi %1 m)").arg(QString::number(dAlt, 'f', 1));
    }
    return text + tr(". Ketinggian rencana ini relatif terhadap home saat Track: lepas landas dari titik yang sama, "
                     "atau rekam ulang dengan Track.");
}

int SprayComplexItem::missionItemCount() const
{
    _ensurePlan();
    return static_cast<int>(_commands.size()) + (_radarMarker() ? 1 : 0);
}

double SprayComplexItem::complexDistance() const
{
    _ensurePlan();
    return _plan.sprayLengthM + _plan.transitLengthM;
}

/*---------------------------------------------------------------------------*/
// VisualMissionItem

QGeoCoordinate SprayComplexItem::coordinate() const
{
    _ensurePlan();
    if (!_plan.path.empty()) {
        return _toGeo(_plan.path.front().p);
    }
    return _origin();
}

QGeoCoordinate SprayComplexItem::exitCoordinate() const
{
    _ensurePlan();
    if (!_plan.path.empty()) {
        return _toGeo(_plan.path.back().p);
    }
    return _origin();
}

double SprayComplexItem::amslEntryAlt() const
{
    double homeAlt = 0.0;
    if (_missionController) {
        const double alt = _missionController->plannedHomePosition().altitude();
        if (!std::isnan(alt)) {
            homeAlt = alt;
        }
    }
    _ensurePlan();
    const double rel = _plan.path.empty() ? _sprayHeightFact.rawValue().toDouble() : _waypointAlt(_plan.path.front().p);
    return rel + homeAlt;
}

int SprayComplexItem::lastSequenceNumber() const
{
    const int count = missionItemCount();
    return (count > 0) ? (_sequenceNumber + count - 1) : _sequenceNumber;
}

VisualMissionItem::ReadyForSaveState SprayComplexItem::readyForSaveState() const
{
    if (!_fieldPolygon.isValid()) {
        return NotReadyForSaveData;
    }
    return ((missionItemCount() > 0) && _trackError.isEmpty()) ? ReadyForSave : NotReadyForSaveData;
}

double SprayComplexItem::greatestDistanceTo(const QGeoCoordinate &other) const
{
    double maxDist = 0.0;
    for (int i = 0; i < _fieldPolygon.count(); ++i) {
        maxDist = qMax(maxDist, _fieldPolygon.vertexCoordinate(i).distanceTo(other));
    }
    return maxDist;
}

void SprayComplexItem::setSequenceNumber(int sequenceNumber)
{
    if (_sequenceNumber != sequenceNumber) {
        _sequenceNumber = sequenceNumber;
        emit sequenceNumberChanged(sequenceNumber);
        emit lastSequenceNumberChanged(lastSequenceNumber());
    }
}

void SprayComplexItem::setCoordinate(const QGeoCoordinate &coord)
{
    // MissionController calls this with the map centre right after creating the item (template /
    // "Pola"): a new spray area starts as a square of kDefaultFieldAreaM2 (0.3 ha) there, the same
    // as the Square tool of the field editor. An existing field is never moved by this.
    if (_fieldPolygon.count() > 0 || !coord.isValid()) {
        return;
    }
    const double half = std::sqrt(kDefaultFieldAreaM2) / 2.0;
    const QGeoCoordinate north = coord.atDistanceAndAzimuth(half, 0);
    const QGeoCoordinate south = coord.atDistanceAndAzimuth(half, 180);
    QList<QGeoCoordinate> square;
    square << north.atDistanceAndAzimuth(half, 270) << north.atDistanceAndAzimuth(half, 90)
           << south.atDistanceAndAzimuth(half, 90) << south.atDistanceAndAzimuth(half, 270);
    _fieldPolygon.appendVertices(square);
}

void SprayComplexItem::applyNewAltitude(double newAltitude)
{
    _sprayHeightFact.setRawValue(newAltitude);
}

void SprayComplexItem::setMissionFlightStatus(MissionFlightStatus_t &missionFlightStatus)
{
    ComplexMissionItem::setMissionFlightStatus(missionFlightStatus);
}

MAV_FRAME SprayComplexItem::_altitudeFrame() const
{
    return (_altitudeModeFact.rawValue().toInt() == AltitudeTerrain) ? MAV_FRAME_GLOBAL_TERRAIN_ALT
                                                                      : MAV_FRAME_GLOBAL_RELATIVE_ALT;
}

void SprayComplexItem::appendMissionItems(QList<MissionItem *> &items, QObject *missionItemParent)
{
    _ensurePlan();

    constexpr double kNaN = std::numeric_limits<double>::quiet_NaN();
    int seqNum = _sequenceNumber;
    const double speed = _spraySpeedFact.rawValue().toDouble();
    const MAV_FRAME frame = _altitudeFrame();

    for (const agri::MissionCommand &cmd : _commands) {
        switch (cmd.type) {
        case agri::CommandType::ChangeSpeed:
            // param1 = 1: ground speed, param3 = -1: throttle unchanged
            items.append(new MissionItem(seqNum++, MAV_CMD_DO_CHANGE_SPEED, MAV_FRAME_MISSION,
                                         1, speed, -1, 0, 0, 0, 0,
                                         true, false, missionItemParent));
            if (_radarMarker()) {
                // read by the FC script (v1.7): keep the downward radar at least this far above
                // the crop / ground; param2 = 0 switches the guard off for this plan
                items.append(new MissionItem(seqNum++, static_cast<MAV_CMD>(AgriProtocol::kMavCmdScriptMessage),
                                             MAV_FRAME_MISSION, AgriProtocol::kRadarGuardMsgId,
                                             _radarGuard ? _radarMinFact.rawValue().toDouble() : 0.0, 0, 0, 0, 0, 0,
                                             true, false, missionItemParent));
            }
            break;
        case agri::CommandType::SprayerOn:
        case agri::CommandType::SprayerOff:
            items.append(new MissionItem(seqNum++, MAV_CMD_DO_SPRAYER, MAV_FRAME_MISSION,
                                         (cmd.type == agri::CommandType::SprayerOn) ? 1.0 : 0.0, 0, 0, 0, 0, 0, 0,
                                         true, false, missionItemParent));
            break;
        case agri::CommandType::Waypoint: {
            const QGeoCoordinate coord = _toGeo(cmd.p);
            items.append(new MissionItem(seqNum++, MAV_CMD_NAV_WAYPOINT, frame,
                                         0,      // hold time
                                         0.0,    // acceptance radius: WPNAV default
                                         0.0,    // pass-through
                                         kNaN,   // yaw unchanged (WP_YAW_BEHAVIOR)
                                         coord.latitude(), coord.longitude(), _waypointAlt(cmd.p),
                                         true, false, missionItemParent));
            break;
        }
        }
    }
}

/*---------------------------------------------------------------------------*/
// Save / load (.plan file)

void SprayComplexItem::save(QJsonArray &missionItems)
{
    // PlanMasterController saves (and uploads) the mission before the geofence: bring the zones
    // into the fence now, in case an edit is still inside the sync delay
    if (_fenceSyncTimer.isActive()) {
        _fenceSyncTimer.stop();
        _syncNoFlyFence();
    }

    QJsonObject saveObject;
    saveObject[JsonParsing::jsonVersionKey]                = 1;
    saveObject[VisualMissionItem::jsonTypeKey]             = VisualMissionItem::jsonTypeComplexItemValue;
    saveObject[ComplexMissionItem::jsonComplexItemTypeKey] = jsonComplexItemTypeValue;
    saveObject[_jsonSwathWidthKey]     = _swathWidthFact.rawValue().toDouble();
    saveObject[_jsonLaneAngleKey]      = _laneAngleFact.rawValue().toDouble();
    saveObject[_jsonSprayHeightKey]    = _sprayHeightFact.rawValue().toDouble();
    saveObject[_jsonAltitudeModeKey]   = _altitudeModeFact.rawValue().toInt();
    saveObject[_jsonSpraySpeedKey]     = _spraySpeedFact.rawValue().toDouble();
    saveObject[_jsonDoseRateKey]       = _doseRateFact.rawValue().toDouble();
    saveObject[_jsonTankCapacityKey]   = _tankCapacityFact.rawValue().toDouble();
    saveObject[_jsonEdgeMarginKey]     = _edgeMarginFact.rawValue().toDouble();
    saveObject[_jsonObstacleMarginKey] = _obstacleMarginFact.rawValue().toDouble();
    saveObject[_jsonMinSegmentKey]     = _minSegmentFact.rawValue().toDouble();
    saveObject[_jsonRadarGuardKey]     = _radarGuard;
    saveObject[_jsonRadarMinKey]       = _radarMinFact.rawValue().toDouble();
    _fieldPolygon.saveToJson(saveObject);

    QJsonArray obstacleArray;
    for (int i = 0; i < _obstacles->count(); ++i) {
        QGCMapPolygon *poly = _obstacles->value<QGCMapPolygon *>(i);
        if (poly && poly->isValid()) {
            QJsonObject obsObject;
            poly->saveToJson(obsObject);
            obstacleArray.append(obsObject);
        }
    }
    saveObject[_jsonObstaclesKey] = obstacleArray;

    if (!_elevation.isEmpty()) {
        QJsonArray points;
        for (const ElevationPoint &e : _elevation) {
            // [lat, lon, base flight height, relAlt, agl, flying]
            points.append(QJsonArray { e.coord.latitude(), e.coord.longitude(), e.base, e.relAlt, e.agl, e.flying });
        }
        QJsonObject elevation;
        elevation[QStringLiteral("version")] = 2;
        elevation[QStringLiteral("points")]  = points;
        if (_trackHome.isValid()) {
            elevation[QStringLiteral("home")] = QJsonArray { _trackHome.latitude(), _trackHome.longitude(),
                                                             std::isnan(_trackHome.altitude()) ? 0.0 : _trackHome.altitude() };
        }
        saveObject[_jsonElevationKey] = elevation;
    }

    missionItems.append(saveObject);
}

bool SprayComplexItem::load(const QJsonObject &complexObject, int sequenceNumber, QString &errorString)
{
    const QList<JsonParsing::KeyValidateInfo> keyInfoList = {
        { JsonParsing::jsonVersionKey,                QJsonValue::Double, true },
        { VisualMissionItem::jsonTypeKey,             QJsonValue::String, true },
        { ComplexMissionItem::jsonComplexItemTypeKey, QJsonValue::String, true },
        { _jsonSwathWidthKey,                         QJsonValue::Double, true },
        { _jsonLaneAngleKey,                          QJsonValue::Double, true },
        { _jsonSprayHeightKey,                        QJsonValue::Double, true },
        { _jsonAltitudeModeKey,                       QJsonValue::Double, true },
        { _jsonSpraySpeedKey,                         QJsonValue::Double, true },
        { _jsonDoseRateKey,                           QJsonValue::Double, true },
        { _jsonTankCapacityKey,                       QJsonValue::Double, true },
        { _jsonEdgeMarginKey,                         QJsonValue::Double, true },
        { _jsonObstacleMarginKey,                     QJsonValue::Double, true },
        { _jsonMinSegmentKey,                         QJsonValue::Double, true },
        { _jsonObstaclesKey,                          QJsonValue::Array,  false },
        { _jsonElevationKey,                          QJsonValue::Object, false },
        { _jsonRadarGuardKey,                         QJsonValue::Bool,   false },
        { _jsonRadarMinKey,                           QJsonValue::Double, false },
        { QGCMapPolygon::jsonPolygonKey,              QJsonValue::Array,  true },
    };
    if (!JsonParsing::validateKeys(complexObject, keyInfoList, errorString)) {
        return false;
    }

    const QString itemType    = complexObject[VisualMissionItem::jsonTypeKey].toString();
    const QString complexType = complexObject[ComplexMissionItem::jsonComplexItemTypeKey].toString();
    if ((itemType != VisualMissionItem::jsonTypeComplexItemValue) || (complexType != jsonComplexItemTypeValue)) {
        errorString = tr("%1 does not support loading this complex mission item type: %2:%3")
                          .arg(qgcApp()->applicationName(), itemType, complexType);
        return false;
    }
    const int version = complexObject[JsonParsing::jsonVersionKey].toInt();
    if (version != 1) {
        errorString = tr("%1 version %2 not supported").arg(jsonComplexItemTypeValue).arg(version);
        return false;
    }

    setSequenceNumber(sequenceNumber);

    _swathWidthFact.setRawValue    (complexObject[_jsonSwathWidthKey].toDouble());
    _laneAngleFact.setRawValue     (complexObject[_jsonLaneAngleKey].toDouble());
    _sprayHeightFact.setRawValue   (complexObject[_jsonSprayHeightKey].toDouble());
    _altitudeModeFact.setRawValue  (complexObject[_jsonAltitudeModeKey].toInt());
    _spraySpeedFact.setRawValue    (complexObject[_jsonSpraySpeedKey].toDouble());
    _doseRateFact.setRawValue      (complexObject[_jsonDoseRateKey].toDouble());
    _tankCapacityFact.setRawValue  (complexObject[_jsonTankCapacityKey].toDouble());
    _edgeMarginFact.setRawValue    (complexObject[_jsonEdgeMarginKey].toDouble());
    _obstacleMarginFact.setRawValue(complexObject[_jsonObstacleMarginKey].toDouble());
    _minSegmentFact.setRawValue    (complexObject[_jsonMinSegmentKey].toDouble());
    _radarGuard = complexObject.contains(_jsonRadarGuardKey) ? complexObject[_jsonRadarGuardKey].toBool() : true;
    if (complexObject.contains(_jsonRadarMinKey)) {
        _radarMinFact.setRawValue(complexObject[_jsonRadarMinKey].toDouble());
    }
    emit radarGuardChanged();

    _fieldPolygon.clear();
    if (!_fieldPolygon.loadFromJson(complexObject, true /* required */, errorString)) {
        return false;
    }

    setSelectedObstacle(-1);
    _obstacles->clearAndDeleteContents();
    const QJsonArray obstacleArray = complexObject[_jsonObstaclesKey].toArray();
    for (const QJsonValue &value : obstacleArray) {
        QGCMapPolygon *const polygon = new QGCMapPolygon(this);
        if (!polygon->loadFromJson(value.toObject(), true, errorString)) {
            delete polygon;
            return false;
        }
        polygon->setDirty(false);
        _connectObstacle(polygon);
        _obstacles->append(polygon);
    }
    _updateInteractivity();

    _elevation.clear();
    _trackHome = QGeoCoordinate();
    if (complexObject.contains(_jsonElevationKey)) {
        const QJsonObject elevation = complexObject[_jsonElevationKey].toObject();
        const bool v2 = elevation[QStringLiteral("version")].toInt() >= 2;
        for (const QJsonValue &v : elevation[QStringLiteral("points")].toArray()) {
            const QJsonArray a = v.toArray();
            if (a.count() < 3) {
                continue;
            }
            ElevationPoint e;
            e.coord  = QGeoCoordinate(a[0].toDouble(), a[1].toDouble());
            // index 2 = base flight height; older files kept the surface there, which together with
            // their spray height (loaded above) gives the same route
            e.base   = a[2].toDouble();
            e.relAlt = a.count() > 3 ? a[3].toDouble() : e.base;
            e.agl    = a.count() > 4 ? a[4].toDouble() : -1.0;
            if (v2) {
                e.flying = a.count() > 5 ? a[5].toBool() : true;
            } else {
                e.flying = !(a.count() > 5 && a[5].toString() == QStringLiteral("darat"));
            }
            if (e.coord.isValid()) {
                _elevation.append(e);
            }
        }
        const QJsonArray home = elevation[QStringLiteral("home")].toArray();
        if (home.count() >= 3) {
            _trackHome = QGeoCoordinate(home[0].toDouble(), home[1].toDouble(), home[2].toDouble());
        }
    }
    emit elevationChanged();

    // A plan file holds its zones in the fence too (kept in step while editing). Older files get
    // them once the whole plan is loaded.
    _fenceMirror.clear();
    for (int i = 0; i < _obstacles->count(); ++i) {
        _fenceMirror.append(_obstacles->value<QGCMapPolygon *>(i)->coordinateList());
    }
    _scheduleFenceSync();

    _recalcNow();
    setDirty(false);
    return true;
}
