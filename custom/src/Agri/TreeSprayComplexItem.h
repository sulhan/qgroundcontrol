#pragma once

#include <limits>

#include <QtCore/QTimer>
#include <QtCore/QVariantList>

#include "ComplexMissionItem.h"
#include "FactMetaData.h"
#include "MissionItem.h"
#include "SettingsFact.h"
#include "TreePlanner.h"

class PlanMasterController;

/// \brief Spraying tree by tree (oil palm): a list of trees, each with position, canopy height and dose.
///
/// Trees are added by tapping the map or with Track (the drone is taken to each tree; its height
/// and the downward radar give the canopy height). Generated mission:
///   DO_CHANGE_SPEED(speed), DO_SPRAYER(0),
///   per tree: NAV_WAYPOINT(tree, canopy + height), DO_SPRAYER(1),
///             NAV_LOITER_TIME(dose / hover flow s, tree, canopy + height), DO_SPRAYER(0)
/// Heights are relative to home. The FC script lets the pump run while hovering (SPRAY_SPEED_MIN
/// 0 during the hover, see docs/PROTOKOL_FC.md). Pump flow at hover = SPRAY_PUMP_MIN.
///
/// Canopy height of a tree (m above home):
///   Track, flying with radar      drone height - radar distance (radar sees the canopy top)
///   Track, flying without radar   drone height - spray height (pilot hovered at spray height)
///   Track on the ground           drone height + tree height  (drone carried to the trunk)
///   map tap                       tree height (ground taken as level with home)
///   edited in the list            the value entered
class TreeSprayComplexItem : public ComplexMissionItem
{
    Q_OBJECT

public:
    explicit TreeSprayComplexItem(PlanMasterController *masterController, bool flyView);
    ~TreeSprayComplexItem() override = default;

    /// List of { coordinate, canopy, flightAlt, dose, applied, seconds, source, refill }
    Q_PROPERTY(QVariantList trees        READ trees        NOTIFY treesChanged)
    Q_PROPERTY(int          treeCount    READ treeCount    NOTIFY treesChanged)
    /// Bumped on every change: map markers bind to it and read tree(index) (no full list per marker)
    Q_PROPERTY(int          treesRevision READ treesRevision NOTIFY treesChanged)
    Q_PROPERTY(int          selectedTree READ selectedTree WRITE setSelectedTree NOTIFY selectedTreeChanged)
    /// true: a tap on the map adds a tree
    Q_PROPERTY(bool         addMode      READ addMode      WRITE setAddMode      NOTIFY addModeChanged)

    Q_PROPERTY(Fact *sprayHeight  READ sprayHeight  CONSTANT)
    Q_PROPERTY(Fact *treeHeight   READ treeHeight   CONSTANT)
    Q_PROPERTY(Fact *defaultDose  READ defaultDose  CONSTANT)
    Q_PROPERTY(Fact *hoverFlow    READ hoverFlow    CONSTANT)
    Q_PROPERTY(Fact *transitSpeed READ transitSpeed CONSTANT)
    Q_PROPERTY(Fact *tankCapacity READ tankCapacity CONSTANT)

    Q_PROPERTY(QVariantList routePath    READ routePath    NOTIFY planChanged)   ///< home, trees, home
    Q_PROPERTY(QVariantList refillPoints READ refillPoints NOTIFY planChanged)   ///< trees where the tank runs empty

    // Summary (same names as SprayComplexItem: the Penyemprotan menu sums them)
    Q_PROPERTY(QString planError       READ planError       NOTIFY planChanged)
    Q_PROPERTY(double  litersRequired  READ litersRequired  NOTIFY planChanged)
    Q_PROPERTY(int     refillsRequired READ refillsRequired NOTIFY planChanged)
    Q_PROPERTY(double  sprayTimeSec    READ sprayTimeSec    NOTIFY planChanged)
    Q_PROPERTY(double  totalTimeSec    READ totalTimeSec    NOTIFY planChanged)
    Q_PROPERTY(double  sprayLengthM    READ sprayLengthM    NOTIFY planChanged)
    Q_PROPERTY(double  transitLengthM  READ transitLengthM  NOTIFY planChanged)
    Q_PROPERTY(double  fieldAreaHa     READ fieldAreaHa     NOTIFY planChanged)
    Q_PROPERTY(int     laneCount       READ laneCount       NOTIFY planChanged)
    Q_PROPERTY(int     missionItemCount READ missionItemCount NOTIFY planChanged)

    QVariantList trees() const;
    int          treeCount() const { return _trees.count(); }
    int          treesRevision() const { return _revision; }
    /// One entry of trees()
    Q_INVOKABLE QVariantMap tree(int index) const;
    int          selectedTree() const { return _selectedTree; }
    void         setSelectedTree(int index);
    bool         addMode() const { return _addMode; }
    void         setAddMode(bool on);

    Fact *sprayHeight()  { return &_sprayHeightFact; }
    Fact *treeHeight()   { return &_treeHeightFact; }
    Fact *defaultDose()  { return &_defaultDoseFact; }
    Fact *hoverFlow()    { return &_hoverFlowFact; }
    Fact *transitSpeed() { return &_transitSpeedFact; }
    Fact *tankCapacity() { return &_tankCapacityFact; }

    QVariantList routePath() const;
    QVariantList refillPoints() const;
    QString      planError() const;
    double       litersRequired() const  { _ensurePlan(); return _plan.litersRequired; }
    int          refillsRequired() const { _ensurePlan(); return _plan.refillsRequired; }
    double       sprayTimeSec() const    { _ensurePlan(); return _plan.sprayTimeS; }
    double       totalTimeSec() const    { _ensurePlan(); return _plan.sprayTimeS + _plan.transitTimeS; }
    double       sprayLengthM() const    { return 0.0; }
    double       transitLengthM() const  { _ensurePlan(); return _plan.distanceM; }
    double       fieldAreaHa() const     { return 0.0; }
    int          laneCount() const       { return _trees.count(); }
    int          missionItemCount() const;

    /// Map tap: tree at coordinate, canopy from the tree height, default dose
    Q_INVOKABLE void addTreeAt(const QGeoCoordinate &coordinate);
    /// Track: tree at the drone. relAlt = drone height above home, agl = downward radar (< 0 none)
    Q_INVOKABLE void addTreeFromVehicle(const QGeoCoordinate &coordinate, double relAlt, double agl, bool flying);
    Q_INVOKABLE void removeTree(int index);
    Q_INVOKABLE void removeLastTree();
    Q_INVOKABLE void moveTree(int index, const QGeoCoordinate &coordinate);
    Q_INVOKABLE void setTreeDose(int index, double doseL);
    Q_INVOKABLE void setTreeCanopy(int index, double canopyAboveHome);
    Q_INVOKABLE void applyDoseToAll(double doseL);
    /// Shortest visiting order from home (nearest neighbour + 2-opt)
    Q_INVOKABLE void optimizeOrder();
    Q_INVOKABLE void clearTrees();

    static constexpr const char *canonicalName            = "Semprot per pohon";
    static constexpr const char *jsonComplexItemTypeValue = "agriTreeSpray";
    static constexpr const char *settingsGroup            = "AgriTree";

    // ComplexMissionItem overrides
    QString        patternName       () const final { return tr(canonicalName); }
    double         complexDistance   () const final { return transitLengthM(); }
    double         minAMSLAltitude   () const final;
    double         maxAMSLAltitude   () const final;
    int            lastSequenceNumber() const final;
    bool           load              (const QJsonObject &complexObject, int sequenceNumber, QString &errorString) final;
    double         greatestDistanceTo(const QGeoCoordinate &other) const final;
    QString        mapVisualQML      () const final { return QStringLiteral("qrc:/qml/Agri/Plan/TreeMapVisual.qml"); }

    // VisualMissionItem overrides
    bool              dirty                    () const final { return _dirty; }
    bool              isSimpleItem             () const final { return false; }
    bool              isStandaloneCoordinate   () const final { return false; }
    bool              specifiesCoordinate      () const final { return !_trees.isEmpty(); }
    bool              specifiesAltitudeOnly    () const final { return false; }
    QString           commandDescription       () const final { return tr("Semprot per pohon"); }
    QString           commandName              () const final { return tr("Semprot per pohon"); }
    QString           abbreviation             () const final { return QStringLiteral("P"); }
    QGeoCoordinate    coordinate               () const final;
    QGeoCoordinate    entryCoordinate          () const final { return coordinate(); }
    QGeoCoordinate    exitCoordinate           () const final;
    bool              exitCoordinateSameAsEntry() const final { return _trees.count() <= 1; }
    double            editableAlt              () const final { return _sprayHeightFact.rawValue().toDouble(); }
    double            amslEntryAlt             () const final;
    double            amslExitAlt              () const final;
    int               sequenceNumber           () const final { return _sequenceNumber; }
    double            specifiedFlightSpeed     () final { return _transitSpeedFact.rawValue().toDouble(); }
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
    void treesChanged();
    void planChanged();
    void selectedTreeChanged(int index);
    void addModeChanged(bool on);

private slots:
    void _setDirty();
    void _changed();
    void _recalcNow();

private:
    struct TreeEntry {
        QGeoCoordinate coord;
        double  ground = std::numeric_limits<double>::quiet_NaN();   ///< m above home, NaN = level with home
        double  canopy = std::numeric_limits<double>::quiet_NaN();   ///< m above home, NaN = ground + tree height
        double  dose   = 0.0;                                        ///< L
        QString source;                                              ///< "peta" | "radar" | "tinggi" | "darat" | "manual"
    };

    double          _canopyOf(const TreeEntry &t) const;
    double          _flightAltOf(const TreeEntry &t) const { return _canopyOf(t) + _sprayHeightFact.rawValue().toDouble(); }
    void            _ensurePlan() const;
    void            _computePlan() const;
    agri::Vec2      _toLocal(const QGeoCoordinate &coord) const;
    QGeoCoordinate  _home() const;
    double          _homeAmsl() const;
    void            _append(const TreeEntry &t);

    int                           _sequenceNumber = 0;
    int                           _revision       = 0;
    int                           _selectedTree   = -1;
    bool                          _addMode        = false;
    QList<TreeEntry>              _trees;
    QMap<QString, FactMetaData *> _metaDataMap;
    SettingsFact                  _sprayHeightFact;
    SettingsFact                  _treeHeightFact;
    SettingsFact                  _defaultDoseFact;
    SettingsFact                  _hoverFlowFact;
    SettingsFact                  _transitSpeedFact;
    SettingsFact                  _tankCapacityFact;
    QTimer                        _recalcTimer;

    mutable bool           _planStale = true;
    mutable agri::TreePlan _plan;

    static constexpr const char *_jsonTreesKey        = "trees";   ///< [[lat, lon, ground|null, canopy|null, dose, source]]
    static constexpr const char *_jsonSprayHeightKey  = "sprayHeight";
    static constexpr const char *_jsonTreeHeightKey   = "treeHeight";
    static constexpr const char *_jsonDefaultDoseKey  = "defaultDose";
    static constexpr const char *_jsonHoverFlowKey    = "hoverFlow";
    static constexpr const char *_jsonTransitSpeedKey = "transitSpeed";
    static constexpr const char *_jsonTankCapacityKey = "tankCapacity";
};
