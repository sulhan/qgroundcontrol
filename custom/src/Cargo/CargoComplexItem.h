#pragma once

#include <limits>

#include <QtCore/QList>
#include <QtCore/QMap>
#include <QtCore/QTimer>
#include <QtCore/QVariantList>

#include "CargoPlanner.h"
#include "ComplexMissionItem.h"
#include "FactMetaData.h"
#include "MissionItem.h"
#include "SettingsFact.h"

class PlanMasterController;

/// \brief "Antar barang": a cargo route. A is the launch point (planned home).
///
///   AB mode        one point, B
///   Waypoint mode  several points, each with its own action (Lewat, Lepas di waypoint, Turun lalu
///                  lepas, Mendarat, Winch) and height
/// The item also holds what happens after the last point (return to A / finish there), so a plan is
/// takeoff + this item. Exact command sequences: CargoPlanner.h and docs/PROTOKOL_FC.md 7.3.
/// Heights are relative to home; release, landing and winch heights are above the ground at the
/// point (ground = height of that ground above the ground at A, typed or read from terrain data).
class CargoComplexItem : public ComplexMissionItem
{
    Q_OBJECT

public:
    explicit CargoComplexItem(PlanMasterController *masterController, bool flyView);
    ~CargoComplexItem() override = default;

    enum RouteMode { ModeAB = 1, ModeWaypoint = 2 };   ///< same numbers as CargoManager::Mode
    Q_ENUM(RouteMode)

    Q_PROPERTY(int  routeMode     READ routeMode     WRITE setRouteMode     NOTIFY routeModeChanged)
    Q_PROPERTY(int  pointCount    READ pointCount    NOTIFY pointsChanged)
    /// Bumped on every change: list rows and markers bind to it and read point(index)
    Q_PROPERTY(int  pointsRevision READ pointsRevision NOTIFY pointsChanged)
    Q_PROPERTY(int  selectedPoint READ selectedPoint WRITE setSelectedPoint NOTIFY selectedPointChanged)
    /// true: a tap on the map adds a point (AB: places B)
    Q_PROPERTY(bool addMode       READ addMode       WRITE setAddMode       NOTIFY addModeChanged)
    /// How several drones work together (CargoFleet::Mode): 0 = this plan is for one drone,
    /// 1 = formation: the mission gathers and waits (CargoFleet moves the drones on),
    /// 2 = multi-lift: only way points, flown by the script on the drones (CargoLift)
    Q_PROPERTY(int  team          READ team          WRITE setTeam          NOTIFY teamChanged)
    Q_PROPERTY(bool formation     READ formation     NOTIFY teamChanged)
    Q_PROPERTY(bool groundBusy    READ groundBusy    NOTIFY groundBusyChanged)

    Q_PROPERTY(Fact *routeAlt      READ routeAlt      CONSTANT)
    Q_PROPERTY(Fact *routeSpeed    READ routeSpeed    CONSTANT)
    Q_PROPERTY(Fact *releaseHeight READ releaseHeight CONSTANT)
    Q_PROPERTY(Fact *winchHeight   READ winchHeight   CONSTANT)
    Q_PROPERTY(Fact *winchSlack    READ winchSlack    CONSTANT)
    Q_PROPERTY(Fact *winchRate     READ winchRate     CONSTANT)
    Q_PROPERTY(Fact *winchHook     READ winchHook     CONSTANT)
    Q_PROPERTY(Fact *releaseWait   READ releaseWait   CONSTANT)
    Q_PROPERTY(Fact *endAction     READ endAction     CONSTANT)
    Q_PROPERTY(Fact *vtolHover     READ vtolHover     CONSTANT)

    Q_PROPERTY(Fact *liftRope      READ liftRope      CONSTANT)
    Q_PROPERTY(Fact *liftSpeed     READ liftSpeed     CONSTANT)

    Q_PROPERTY(bool         isVtol           READ isVtol           CONSTANT)
    Q_PROPERTY(QVariantList routePath        READ routePath        NOTIFY planChanged)   ///< A, points
    Q_PROPERTY(bool         returnsHome      READ returnsHome      NOTIFY planChanged)
    Q_PROPERTY(QString      planError        READ planError        NOTIFY planChanged)
    Q_PROPERTY(QStringList  planWarnings     READ planWarnings     NOTIFY planChanged)
    Q_PROPERTY(int          deliveryCount    READ deliveryCount    NOTIFY planChanged)
    Q_PROPERTY(double       routeLengthM     READ routeLengthM     NOTIFY planChanged)
    Q_PROPERTY(double       totalTimeSec     READ totalTimeSec     NOTIFY planChanged)
    Q_PROPERTY(double       winchLengthM     READ winchLengthM     NOTIFY planChanged)
    Q_PROPERTY(int          missionItemCount READ missionItemCount NOTIFY planChanged)

    int  routeMode() const      { return _routeMode; }
    void setRouteMode(int mode);
    int  pointCount() const     { return static_cast<int>(_points.count()); }
    int  pointsRevision() const { return _revision; }
    int  selectedPoint() const  { return _selectedPoint; }
    void setSelectedPoint(int index);
    bool addMode() const        { return _addMode; }
    void setAddMode(bool on);
    enum Team { TeamNone = 0, TeamFormation = 1, TeamLift = 2 };
    int  team() const           { return _team; }
    void setTeam(int team);
    bool formation() const      { return _team == TeamFormation; }
    bool lift() const           { return _team == TeamLift; }
    bool groundBusy() const     { return _groundBusy; }

    Fact *routeAlt()      { return &_routeAltFact; }
    Fact *routeSpeed()    { return &_routeSpeedFact; }
    Fact *releaseHeight() { return &_releaseHeightFact; }
    Fact *winchHeight()   { return &_winchHeightFact; }
    Fact *winchSlack()    { return &_winchSlackFact; }
    Fact *winchRate()     { return &_winchRateFact; }
    Fact *winchHook()     { return &_winchHookFact; }
    Fact *releaseWait()   { return &_releaseWaitFact; }
    Fact *endAction()     { return &_endActionFact; }
    Fact *vtolHover()     { return &_vtolHoverFact; }

    Fact *liftRope()      { return &_liftRopeFact; }
    Fact *liftSpeed()     { return &_liftSpeedFact; }
    double ropeLengthM() const  { return _liftRopeFact.rawValue().toDouble(); }
    double liftSpeedMs() const  { return _liftSpeedFact.rawValue().toDouble(); }
    double lastGroundM() const  { return _points.isEmpty() ? 0.0 : _points.last().ground; }

    bool         isVtol() const;
    QVariantList routePath() const;
    bool         returnsHome() const;
    QString      planError() const;
    QStringList  planWarnings() const;
    int          deliveryCount() const;
    double       routeLengthM() const;
    double       totalTimeSec() const;
    double       winchLengthM() const { return cargo::winchLengthM(_params()); }
    int          missionItemCount() const;

    /// { coordinate, alt, altDefault, action, ground, groundSource ("" | "terrain" | "manual") }
    Q_INVOKABLE QVariantMap point(int index) const;
    /// true if any point uses the action (editor shows only the settings in use)
    Q_INVOKABLE bool usesAction(int action) const;
    /// AB: places B. Waypoint: adds a point; the last point is a delivery, earlier ones "Lewat".
    Q_INVOKABLE void addPoint(const QGeoCoordinate &coordinate);
    Q_INVOKABLE void movePoint(int index, const QGeoCoordinate &coordinate);
    Q_INVOKABLE void removePoint(int index);
    Q_INVOKABLE void shiftPoint(int index, int direction);
    Q_INVOKABLE void clearPoints();
    Q_INVOKABLE void setPointAction(int index, int action);
    Q_INVOKABLE void setPointAlt(int index, double alt);        ///< NaN = follow "Tinggi terbang"
    Q_INVOKABLE void setPointGround(int index, double ground);
    /// Ground heights of all points relative to A from the terrain data QGC uses
    Q_INVOKABLE void fetchGround();
    /// Swap A and B (AB mode): the plan then starts at the old B
    Q_INVOKABLE void swapAB();

    /// Mission items of another drone of the formation: every position moved by north / east [m],
    /// route heights raised by altOffset [m].
    void appendFormationItems(QList<MissionItem *> &items, QObject *missionItemParent,
                              double north, double east, double altOffset);
    /// Empty if the route can also be flown altOffset higher
    QString planErrorAt(double altOffset) const;

    static constexpr const char *canonicalName            = "Antar barang";
    static constexpr const char *jsonComplexItemTypeValue = "cargoDelivery";
    static constexpr const char *settingsGroup            = "CargoDelivery";

    // ComplexMissionItem overrides
    QString        patternName       () const final { return tr(canonicalName); }
    double         complexDistance   () const final;
    double         minAMSLAltitude   () const final;
    double         maxAMSLAltitude   () const final;
    int            lastSequenceNumber() const final;
    bool           load              (const QJsonObject &complexObject, int sequenceNumber, QString &errorString) final;
    double         greatestDistanceTo(const QGeoCoordinate &other) const final;
    QString        mapVisualQML      () const final { return QStringLiteral("qrc:/qml/Iteragri/Cargo/CargoMapVisual.qml"); }

    // VisualMissionItem overrides
    bool              dirty                    () const final { return _dirty; }
    bool              isSimpleItem             () const final { return false; }
    bool              isStandaloneCoordinate   () const final { return false; }
    bool              specifiesCoordinate      () const final { return !_points.isEmpty(); }
    bool              specifiesAltitudeOnly    () const final { return false; }
    QString           commandDescription       () const final { return tr("Antar barang ke titik tujuan"); }
    QString           commandName              () const final { return tr("Antar barang"); }
    QString           abbreviation             () const final { return QStringLiteral("C"); }
    QGeoCoordinate    coordinate               () const final;
    QGeoCoordinate    entryCoordinate          () const final { return coordinate(); }
    QGeoCoordinate    exitCoordinate           () const final;
    bool              exitCoordinateSameAsEntry() const final { return _points.count() <= 1; }
    double            editableAlt              () const final { return _routeAltFact.rawValue().toDouble(); }
    double            amslEntryAlt             () const final;
    double            amslExitAlt              () const final;
    int               sequenceNumber           () const final { return _sequenceNumber; }
    double            specifiedFlightSpeed     () final { return _routeSpeedFact.rawValue().toDouble(); }
    double            specifiedGimbalYaw       () final { return std::numeric_limits<double>::quiet_NaN(); }
    double            specifiedGimbalPitch     () final { return std::numeric_limits<double>::quiet_NaN(); }
    void              appendMissionItems       (QList<MissionItem *> &items, QObject *missionItemParent) final;
    void              applyNewAltitude         (double newAltitude) final;
    double            additionalTimeDelay      () const final;
    ReadyForSaveState readyForSaveState        () const final;
    void              setDirty                 (bool dirty) final;
    void              setCoordinate            (const QGeoCoordinate &coord) final;
    void              setSequenceNumber        (int sequenceNumber) final;
    void              save                     (QJsonArray &missionItems) final;

signals:
    void routeModeChanged();
    void pointsChanged();
    void planChanged();
    void selectedPointChanged(int index);
    void addModeChanged(bool on);
    void teamChanged();
    void groundBusyChanged();

private slots:
    void _setDirty();
    void _changed();

private:
    struct Point {
        QGeoCoordinate coord;
        cargo::Action  action = cargo::Action::Pass;
        double         alt    = std::numeric_limits<double>::quiet_NaN();   ///< NaN = "Tinggi terbang"
        double         ground = 0.0;
        QString        groundSource;
    };

    bool                     _valid(int index) const { return (index >= 0) && (index < _points.count()); }
    double                   _altOf(const Point &p) const;
    std::vector<cargo::Stop> _stops() const;
    cargo::Params            _params(double altOffset = 0.0) const;
    QGeoCoordinate           _home() const;
    double                   _homeAmsl() const;
    QString                  _liftError() const;
    void                     _append(QList<MissionItem *> &items, QObject *parent, double north, double east, double altOffset);
    void                     _edited();

    int                           _sequenceNumber = 0;
    int                           _revision       = 0;
    int                           _routeMode      = ModeAB;
    int                           _selectedPoint  = -1;
    bool                          _addMode        = false;
    int                           _team           = TeamNone;
    bool                          _groundBusy     = false;
    QList<Point>                  _points;
    QMap<QString, FactMetaData *> _metaDataMap;
    SettingsFact                  _routeAltFact;
    SettingsFact                  _routeSpeedFact;
    SettingsFact                  _releaseHeightFact;
    SettingsFact                  _winchHeightFact;
    SettingsFact                  _winchSlackFact;
    SettingsFact                  _winchRateFact;
    SettingsFact                  _winchHookFact;
    SettingsFact                  _releaseWaitFact;
    SettingsFact                  _endActionFact;
    SettingsFact                  _vtolHoverFact;
    SettingsFact                  _liftRopeFact;
    SettingsFact                  _liftSpeedFact;
};
