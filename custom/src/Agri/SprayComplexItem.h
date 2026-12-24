#pragma once

#include <limits>

#include <QtCore/QTimer>
#include <QtCore/QVariantList>

#include "ComplexMissionItem.h"
#include "FactMetaData.h"
#include "MissionItem.h"
#include "QGCMapPolygon.h"
#include "QmlObjectListModel.h"
#include "SettingsFact.h"
#include "SprayPlanner.h"
#include "SurfaceModel.h"

class PlanMasterController;

/// \brief Agricultural spray plan: field polygon + obstacles -> lanes with DO_SPRAYER on/off.
///
/// Generated mission (per item):
///   DO_CHANGE_SPEED(spray speed), DO_SPRAYER(0),
///   then for every route point: NAV_WAYPOINT, followed by DO_SPRAYER(1) where a spray leg
///   starts and DO_SPRAYER(0) where it ends.
/// ArduPilot executes DO commands placed after a waypoint when that waypoint is reached,
/// so the pump runs exactly on the lane legs. Altitude: relative to home, terrain
/// (MAV_FRAME_GLOBAL_TERRAIN_ALT, uses the downward rangefinder with WPNAV_RFND_USE=1), or
/// "Ikuti track": a sloped surface linear between the points saved with the Track tool
/// (SurfaceModel); every waypoint then gets surface + spray height above home, and the lanes get
/// an extra waypoint where they pass from one triangle of points into one with another slope.
class SprayComplexItem : public ComplexMissionItem
{
    Q_OBJECT

public:
    explicit SprayComplexItem(PlanMasterController *masterController,
                              bool flyView,
                              const QString &kmlOrShpFile = QString());
    ~SprayComplexItem() override;

    Q_PROPERTY(QGCMapPolygon      *fieldPolygon     READ fieldPolygon     CONSTANT)
    Q_PROPERTY(QmlObjectListModel *obstacles        READ obstacles        CONSTANT)
    Q_PROPERTY(int                 selectedObstacle READ selectedObstacle WRITE setSelectedObstacle NOTIFY selectedObstacleChanged)

    Q_PROPERTY(Fact *swathWidth     READ swathWidth     CONSTANT)
    Q_PROPERTY(Fact *laneAngle      READ laneAngle      CONSTANT)
    Q_PROPERTY(Fact *sprayHeight    READ sprayHeight    CONSTANT)
    Q_PROPERTY(Fact *altitudeMode   READ altitudeMode   CONSTANT)
    Q_PROPERTY(Fact *spraySpeed     READ spraySpeed     CONSTANT)
    Q_PROPERTY(Fact *doseRate       READ doseRate       CONSTANT)
    Q_PROPERTY(Fact *tankCapacity   READ tankCapacity   CONSTANT)
    Q_PROPERTY(Fact *edgeMargin     READ edgeMargin     CONSTANT)
    Q_PROPERTY(Fact *obstacleMargin READ obstacleMargin CONSTANT)
    Q_PROPERTY(Fact *minSegment     READ minSegment     CONSTANT)
    Q_PROPERTY(Fact *radarMin       READ radarMin       CONSTANT)

    // Track altitude (sloped fields): elevation points recorded with the Track tool
    /// List of { coordinate, surface (base flight height above home), alt (surface + spray height),
    /// relAlt (drone when saved), agl (radar then, -1 none), flying, basis ("terbang" | "darat") }
    Q_PROPERTY(QVariantList   elevationPoints   READ elevationPoints   NOTIFY elevationChanged)
    Q_PROPERTY(int            elevationCount    READ elevationCount    NOTIFY elevationChanged)
    /// Home of the drone while tracking (altitude = AMSL): heights are relative to it
    Q_PROPERTY(QGeoCoordinate trackHome         READ trackHome         NOTIFY elevationChanged)
    Q_PROPERTY(double         surfaceSlopeDeg   READ surfaceSlopeDeg   NOTIFY elevationChanged)
    Q_PROPERTY(double         surfaceMin        READ surfaceMin        NOTIFY elevationChanged)
    Q_PROPERTY(double         surfaceMax        READ surfaceMax        NOTIFY elevationChanged)
    /// Flight height (relative home) at the lowest / highest saved point = surface + spray height
    Q_PROPERTY(double         flightAltMin      READ flightAltMin      NOTIFY elevationChanged)
    Q_PROPERTY(double         flightAltMax      READ flightAltMax      NOTIFY elevationChanged)
    /// Points saved with the drone on the ground (they get kGroundClearanceM on top)
    Q_PROPERTY(int            groundPointCount  READ groundPointCount  NOTIFY elevationChanged)
    /// "Ikuti track": the FC script keeps the downward radar at least radarMin (default on)
    Q_PROPERTY(bool           radarGuard        READ radarGuard        WRITE setRadarGuard NOTIFY radarGuardChanged)
    /// Lanes fly straight from end to end: largest height the straight line runs below the
    /// surface between the saved points (only when they are not on one plane) [m]
    Q_PROPERTY(double         trackChordGap     READ trackChordGap     NOTIFY planChanged)
    Q_PROPERTY(bool           followTrack       READ followTrack       NOTIFY planChanged)
    /// Points recorded so far by a Track still running on the map (-1 = none running).
    /// They are handed over with setTrackElevation() when it ends (Selesai).
    Q_PROPERTY(int            pendingElevationCount READ pendingElevationCount NOTIFY pendingElevationChanged)

    // Route visuals for the map
    Q_PROPERTY(QVariantList routePath     READ routePath     NOTIFY planChanged)   ///< Whole route, QGeoCoordinate list
    Q_PROPERTY(QVariantList sprayLegs     READ sprayLegs     NOTIFY planChanged)   ///< List of [start, end] coordinate pairs
    Q_PROPERTY(QVariantList refillPoints  READ refillPoints  NOTIFY planChanged)   ///< Predicted tank-empty points

    // Plan summary
    Q_PROPERTY(QString planError        READ planError        NOTIFY planChanged)
    Q_PROPERTY(bool    routingWarning   READ routingWarning   NOTIFY planChanged)
    Q_PROPERTY(double  fieldAreaHa      READ fieldAreaHa      NOTIFY planChanged)
    Q_PROPERTY(double  coveredAreaHa    READ coveredAreaHa    NOTIFY planChanged)
    Q_PROPERTY(double  litersRequired   READ litersRequired   NOTIFY planChanged)
    Q_PROPERTY(int     refillsRequired  READ refillsRequired  NOTIFY planChanged)
    Q_PROPERTY(double  flowLPerMin      READ flowLPerMin      NOTIFY planChanged)
    Q_PROPERTY(double  sprayTimeSec     READ sprayTimeSec     NOTIFY planChanged)
    Q_PROPERTY(double  totalTimeSec     READ totalTimeSec     NOTIFY planChanged)
    Q_PROPERTY(double  sprayLengthM     READ sprayLengthM     NOTIFY planChanged)
    Q_PROPERTY(double  transitLengthM   READ transitLengthM   NOTIFY planChanged)
    Q_PROPERTY(int     laneCount        READ laneCount        NOTIFY planChanged)
    Q_PROPERTY(int     segmentCount     READ segmentCount     NOTIFY planChanged)
    Q_PROPERTY(int     missionItemCount READ missionItemCount NOTIFY planChanged)

    QGCMapPolygon      *fieldPolygon()     { return &_fieldPolygon; }
    QmlObjectListModel *obstacles()        { return _obstacles; }
    int                 selectedObstacle() const { return _selectedObstacle; }
    void                setSelectedObstacle(int index);

    Fact *swathWidth()     { return &_swathWidthFact; }
    Fact *laneAngle()      { return &_laneAngleFact; }
    Fact *sprayHeight()    { return &_sprayHeightFact; }
    Fact *altitudeMode()   { return &_altitudeModeFact; }
    Fact *spraySpeed()     { return &_spraySpeedFact; }
    Fact *doseRate()       { return &_doseRateFact; }
    Fact *tankCapacity()   { return &_tankCapacityFact; }
    Fact *edgeMargin()     { return &_edgeMarginFact; }
    Fact *obstacleMargin() { return &_obstacleMarginFact; }
    Fact *minSegment()     { return &_minSegmentFact; }
    Fact *radarMin()       { return &_radarMinFact; }

    QVariantList   elevationPoints() const;
    int            elevationCount() const { return _elevation.count(); }
    QGeoCoordinate trackHome() const { return _trackHome; }
    double         surfaceSlopeDeg() const;
    double         surfaceMin() const;
    double         surfaceMax() const;
    double         flightAltMin() const { return surfaceMin() + _sprayHeightFact.rawValue().toDouble(); }
    double         flightAltMax() const { return surfaceMax() + _sprayHeightFact.rawValue().toDouble(); }
    int            groundPointCount() const;
    bool           radarGuard() const { return _radarGuard; }
    void           setRadarGuard(bool on);
    double         trackChordGap() const { _ensurePlan(); return _chordGap; }
    bool           followTrack() const { return _altitudeModeFact.rawValue().toInt() == AltitudeTrack; }
    int            pendingElevationCount() const { return _pendingElevation; }

    /// Elevation points from the Track tool and switches to "Ikuti track" (spray height 0 when it
    /// was another mode). Replaces the old points, or with append adds to them (heights moved onto
    /// the first home's altitude). points: list of { lat, lon (or coordinate), relAlt (drone height
    /// above home), agl (downward radar, < 0 = none), flying }. Flight height at a point = relAlt,
    /// + kGroundClearanceM when the drone stood on the ground, + spray height. Returns the number
    /// of points taken (0: nothing changed).
    Q_INVOKABLE int  setTrackElevation(const QVariantList &points, const QGeoCoordinate &home, bool append = false);
    /// Altitude mode chosen in the editor: entering "Ikuti track" sets spray height 0 (the route
    /// has the drone's heights when the points were saved), leaving it sets the 3 m default back
    Q_INVOKABLE void selectAltitudeMode(int mode);
    Q_INVOKABLE void setPendingElevationCount(int count);
    Q_INVOKABLE void clearElevation();
    /// Text when home of vehicle is not where the track was recorded (heights would be off), else ""
    Q_INVOKABLE QString homeMismatch(const QGeoCoordinate &vehicleHome) const;

    QVariantList routePath() const;
    QVariantList sprayLegs() const;
    QVariantList refillPoints() const;
    QString      planError() const;
    bool         routingWarning() const   { _ensurePlan(); return _plan.routingFallback; }
    double       fieldAreaHa() const      { _ensurePlan(); return _plan.fieldAreaM2 / 10000.0; }
    double       coveredAreaHa() const    { _ensurePlan(); return _plan.coveredAreaM2 / 10000.0; }
    double       litersRequired() const   { _ensurePlan(); return _plan.litersRequired; }
    int          refillsRequired() const  { _ensurePlan(); return _plan.refillsRequired; }
    double       flowLPerMin() const      { _ensurePlan(); return _plan.flowLPerMin; }
    double       sprayTimeSec() const     { _ensurePlan(); return _plan.sprayTimeS; }
    double       totalTimeSec() const     { _ensurePlan(); return _plan.sprayTimeS + _plan.transitTimeS; }
    double       sprayLengthM() const     { _ensurePlan(); return _plan.sprayLengthM; }
    double       transitLengthM() const   { _ensurePlan(); return _plan.transitLengthM; }
    int          laneCount() const        { _ensurePlan(); return _plan.laneCount; }
    int          segmentCount() const     { _ensurePlan(); return _plan.segmentCount; }
    int          missionItemCount() const;

    // Polygon capture callbacks used by the editor / QGCMapPolygonVisuals
    Q_INVOKABLE void clearPolygon()                                          { _fieldPolygon.clear(); }
    Q_INVOKABLE void addPolygonCoordinate(const QGeoCoordinate &coordinate) { _fieldPolygon.appendVertex(coordinate); }
    Q_INVOKABLE void adjustPolygonCoordinate(int vertexIndex, const QGeoCoordinate &coordinate) { _fieldPolygon.adjustVertex(vertexIndex, coordinate); }

    /// Adds a square obstacle (sideMeters) centred on the coordinate and selects it for editing.
    Q_INVOKABLE void addObstacle(const QGeoCoordinate &center, double sideMeters = 10.0);
    Q_INVOKABLE void removeObstacle(int index);
    /// Sets the lane angle that gives the fewest lanes for the current field.
    Q_INVOKABLE void autoLaneAngle();

    static constexpr const char *canonicalName            = "Penyemprotan";
    static constexpr const char *jsonComplexItemTypeValue = "agriSpray";
    static constexpr const char *settingsGroup            = "AgriSpray";

    // ComplexMissionItem overrides
    QString        patternName       () const final { return tr(canonicalName); }
    double         complexDistance   () const final;
    double         minAMSLAltitude   () const final { return amslEntryAlt(); }
    double         maxAMSLAltitude   () const final { return amslExitAlt(); }
    int            lastSequenceNumber() const final;
    bool           load              (const QJsonObject &complexObject, int sequenceNumber, QString &errorString) final;
    double         greatestDistanceTo(const QGeoCoordinate &other) const final;
    QString        mapVisualQML      () const final { return QStringLiteral("qrc:/qml/Agri/Plan/SprayMapVisual.qml"); }

    // VisualMissionItem overrides
    bool              dirty                    () const final { return _dirty; }
    bool              isSimpleItem             () const final { return false; }
    bool              isStandaloneCoordinate   () const final { return false; }
    bool              specifiesCoordinate      () const final { return _fieldPolygon.isValid(); }
    bool              specifiesAltitudeOnly    () const final { return false; }
    QString           commandDescription       () const final { return tr("Penyemprotan lahan"); }
    QString           commandName              () const final { return tr("Penyemprotan"); }
    QString           abbreviation             () const final { return QStringLiteral("S"); }
    QGeoCoordinate    coordinate               () const final;
    QGeoCoordinate    entryCoordinate          () const final { return coordinate(); }
    QGeoCoordinate    exitCoordinate           () const final;
    bool              exitCoordinateSameAsEntry() const final { return false; }
    double            editableAlt              () const final { return _sprayHeightFact.rawValue().toDouble(); }
    double            amslEntryAlt             () const final;
    double            amslExitAlt              () const final { return amslEntryAlt(); }
    int               sequenceNumber           () const final { return _sequenceNumber; }
    double            specifiedFlightSpeed     () final { return _spraySpeedFact.rawValue().toDouble(); }
    double            specifiedGimbalYaw       () final { return std::numeric_limits<double>::quiet_NaN(); }
    double            specifiedGimbalPitch     () final { return std::numeric_limits<double>::quiet_NaN(); }
    void              appendMissionItems       (QList<MissionItem *> &items, QObject *missionItemParent) final;
    void              setMissionFlightStatus   (MissionFlightStatus_t &missionFlightStatus) final;
    void              applyNewAltitude         (double newAltitude) final;
    double            additionalTimeDelay      () const final { return 0; }
    ReadyForSaveState readyForSaveState        () const final;
    void              setDirty                 (bool dirty) final;
    void              setCoordinate            (const QGeoCoordinate &coord) final;

    static constexpr double kDefaultFieldAreaM2 = 3000.0;   ///< new spray area: 0.3 ha square
    void              setSequenceNumber        (int sequenceNumber) final;
    void              save                     (QJsonArray &missionItems) final;

signals:
    void planChanged();
    void elevationChanged();
    void pendingElevationChanged();
    void radarGuardChanged();
    void selectedObstacleChanged(int index);

private slots:
    void _setDirty();
    void _scheduleRecalc();
    void _recalcNow();
    /// No-fly zones also go to the plan's geofence as exclusion polygons, uploaded with the mission,
    /// so the FC keeps RTL / GUIDED / manual flight out of them as well (see NoFlyGuard)
    void _scheduleFenceSync();
    void _syncNoFlyFence();

private:
public:
    enum AltitudeMode {
        AltitudeRelative = 0,
        AltitudeTerrain  = 1,
        AltitudeTrack    = 2,   ///< surface from Track elevation points, relative-to-home frame
    };
    Q_ENUM(AltitudeMode)

private:
    /// A saved Track point
    struct ElevationPoint {
        QGeoCoordinate coord;
        double base    = 0.0;   ///< flight height above home without spray height [m]
        double relAlt  = 0.0;   ///< drone height above home when saved
        double agl     = -1.0;  ///< downward radar then, -1 = none (kept for information)
        bool   flying  = true;  ///< false: the drone stood / was carried on the ground
    };
    double  _surfaceOf(const ElevationPoint &e) const { return e.base; }
    bool    _radarMarker() const;   ///< mission gets the radar guard item (DO_SEND_SCRIPT_MESSAGE)
    double _waypointAlt(const agri::Vec2 &p) const;

    void            _ensurePlan() const;
    void            _computePlan() const;
    void            _connectObstacle(QGCMapPolygon *polygon);
    void            _updateInteractivity();
    agri::Vec2      _toLocal(const QGeoCoordinate &coord) const;
    QGeoCoordinate  _toGeo(const agri::Vec2 &v) const;
    QGeoCoordinate  _origin() const;
    MAV_FRAME       _altitudeFrame() const;

    int                           _sequenceNumber   = 0;
    int                           _selectedObstacle = -1;
    QGCMapPolygon                 _fieldPolygon;
    QmlObjectListModel           *_obstacles = nullptr;
    QMap<QString, FactMetaData *> _metaDataMap;
    SettingsFact                  _swathWidthFact;
    SettingsFact                  _laneAngleFact;
    SettingsFact                  _sprayHeightFact;
    SettingsFact                  _altitudeModeFact;
    SettingsFact                  _spraySpeedFact;
    SettingsFact                  _doseRateFact;
    SettingsFact                  _tankCapacityFact;
    SettingsFact                  _edgeMarginFact;
    SettingsFact                  _obstacleMarginFact;
    SettingsFact                  _minSegmentFact;
    SettingsFact                  _radarMinFact;
    QTimer                        _recalcTimer;
    QTimer                        _fenceSyncTimer;
    QList<QList<QGeoCoordinate>>  _fenceMirror;   ///< zone shapes last written to the geofence
    QList<ElevationPoint>         _elevation;
    QGeoCoordinate                _trackHome;

    // Plan cache (lazily recomputed, hence mutable)
    mutable bool                             _planStale = true;
    mutable agri::SprayPlan                  _plan;
    mutable std::vector<agri::MissionCommand> _commands;
    mutable QGeoCoordinate                   _planOrigin;
    mutable agri::SurfaceModel               _surface;      ///< valid in "Ikuti track" mode
    mutable QString                          _trackError;
    mutable double                           _chordGap = 0.0;
    int                                      _pendingElevation = -1;
    bool                                     _radarGuard = true;

    static constexpr const char *_jsonSwathWidthKey     = "swathWidth";
    static constexpr const char *_jsonLaneAngleKey      = "laneAngle";
    static constexpr const char *_jsonSprayHeightKey    = "sprayHeight";
    static constexpr const char *_jsonAltitudeModeKey   = "altitudeMode";
    static constexpr const char *_jsonSpraySpeedKey     = "spraySpeed";
    static constexpr const char *_jsonDoseRateKey       = "doseRate";
    static constexpr const char *_jsonTankCapacityKey   = "tankCapacity";
    static constexpr const char *_jsonEdgeMarginKey     = "edgeMargin";
    static constexpr const char *_jsonObstacleMarginKey = "obstacleMargin";
    static constexpr const char *_jsonMinSegmentKey     = "minSegment";
    static constexpr const char *_jsonObstaclesKey      = "obstacles";
    static constexpr const char *_jsonElevationKey      = "trackElevation";   ///< { version: 2, home: [lat, lon, amsl], points: [[lat, lon, base, relAlt, agl, flying]] }
    static constexpr const char *_jsonRadarGuardKey     = "radarGuard";
    static constexpr const char *_jsonRadarMinKey       = "radarMin";
};
