#pragma once

#include <QtCore/QList>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QString>
#include <QtCore/QStringList>
#include <QtCore/QTimer>
#include <QtCore/QVariantList>
#include <QtPositioning/QGeoCoordinate>

#include "CargoFormation.h"

class CargoComplexItem;
class PlanMasterController;
class Vehicle;

/// \brief Cargo formation: 2-4 drones flying the same route side by side.
///
/// Every drone has its own complete mission (leader's route moved to its slot, CargoFormation.h),
/// so a drone never depends on another one or on the GCS to keep flying or to get home. The missions
/// contain waiting places (NAV_LOITER_UNLIM): above the launch point, and after every delivery.
///   - first waiting place: the operator starts the route (go)
///   - later ones: the GCS moves all drones on as soon as all of them have arrived
/// Without a GCS link the drones wait there until the operator or their own failsafe acts.
///
/// The mode also covers drones with a mission of their own (each drone is planned and uploaded by
/// itself, plans per drone: PlanStore) and the multi-lift of one load (CargoLift).
///
/// QML: QGroundControl.corePlugin.cargo.fleet
class CargoFleet : public QObject
{
    Q_OBJECT

    Q_PROPERTY(int          mode        READ mode        WRITE setMode        NOTIFY settingsChanged)   ///< Mode
    Q_PROPERTY(int          count       READ count       WRITE setCount       NOTIFY settingsChanged)   ///< 2-4
    Q_PROPERTY(double       spacing     READ spacing     WRITE setSpacing     NOTIFY settingsChanged)   ///< [m]
    Q_PROPERTY(double       heightStep  READ heightStep  WRITE setHeightStep  NOTIFY settingsChanged)   ///< [m] per slot
    Q_PROPERTY(bool         autoHeading READ autoHeading WRITE setAutoHeading NOTIFY settingsChanged)   ///< front = first leg of the route
    Q_PROPERTY(double       heading     READ heading     WRITE setHeading     NOTIFY settingsChanged)   ///< [deg]

    /// Drones of the last upload, in slot order: [{ id, slot, text, waiting, flying }]
    Q_PROPERTY(QVariantList members     READ members     NOTIFY stateChanged)
    Q_PROPERTY(bool         active      READ active      NOTIFY stateChanged)   ///< a formation is uploaded
    Q_PROPERTY(bool         canGo       READ canGo       NOTIFY stateChanged)   ///< all flying drones wait at the same place
    Q_PROPERTY(QString      stateText   READ stateText   NOTIFY stateChanged)
    Q_PROPERTY(bool         uploading   READ uploading   NOTIFY stateChanged)

public:
    explicit CargoFleet(QObject *parent = nullptr);

    /// Same numbers as CargoComplexItem::Team
    enum Mode { ModeOwn = 0, ModeFormation = 1, ModeLift = 2 };
    Q_ENUM(Mode)

    int    mode() const        { return _mode; }
    int    count() const       { return _count; }
    double spacing() const     { return _spacing; }
    double heightStep() const  { return _heightStep; }
    bool   autoHeading() const { return _autoHeading; }
    double heading() const     { return _heading; }
    void   setMode(int mode);
    void   setCount(int count);
    void   setSpacing(double meters);
    void   setHeightStep(double meters);
    void   setAutoHeading(bool on);
    void   setHeading(double degrees);

    QVariantList members() const;
    bool         active() const    { return !_members.isEmpty(); }
    bool         canGo() const;
    QString      stateText() const;
    bool         uploading() const { return _uploading > 0; }

    /// Drones the next upload would use (leader first): connected drones, the plan's drone in front
    Q_INVOKABLE QVariantList candidateIds(QObject *planMasterController) const;
    /// Empty if the formation can be uploaded now
    Q_INVOKABLE QString      uploadError(QObject *planMasterController) const;
    /// Remarks (RTL height), one per line
    Q_INVOKABLE QStringList  uploadWarnings(QObject *planMasterController) const;
    /// Slot positions around a point of the route, slot 1 first (map preview)
    Q_INVOKABLE QVariantList slotsAround(QObject *planMasterController, const QGeoCoordinate &center) const;
    /// Sends the followers their missions. Call together with the leader's normal upload.
    Q_INVOKABLE bool         uploadFollowers(QObject *planMasterController);

    /// Moves every waiting drone on
    Q_INVOKABLE void go();
    Q_INVOKABLE void releaseAll();
    Q_INVOKABLE void returnAll();
    /// Forget the formation (the drones keep their missions)
    Q_INVOKABLE void disband();

    // ---- drones with a mission of their own ----
    /// Connected drones: [{ id, current, waypoints, vehicle }]
    Q_INVOKABLE QVariantList drones(QObject *planMasterController) const;
    /// Places where the plan in the editor comes close to the mission on another drone, one line per drone
    Q_INVOKABLE QStringList  routeConflicts(QObject *planMasterController) const;

    static CargoComplexItem *cargoItem(PlanMasterController *pmc);
    QList<Vehicle *>         candidates(PlanMasterController *pmc) const;

signals:
    void settingsChanged();
    void stateChanged();

private slots:
    void _tick();

private:
    struct Member {
        QPointer<Vehicle> vehicle;
        int               id     = 0;
        int               slot   = 0;
        bool              failed = false;   ///< upload failed
    };

    void                  _save() const;
    double                _headingFor(const CargoComplexItem *item, const QGeoCoordinate &home) const;
    cargo::FormationInput _input(const QList<Vehicle *> &drones, double headingDeg) const;
    /// index of the waiting place the drone hovers at, -1 = none
    static int            _waitingAt(Vehicle *vehicle);
    static bool           _firstWait(Vehicle *vehicle, int index);
    static bool           _inMission(Vehicle *vehicle);

    int           _mode        = ModeOwn;
    int           _count       = 2;
    double        _spacing     = 15.0;
    double        _heightStep  = 5.0;
    bool          _autoHeading = true;
    double        _heading     = 0.0;
    QList<Member> _members;
    int           _uploading   = 0;
    int           _goneAt      = -1;    ///< waiting place already left (go is sent once)
    QTimer        _timer;
};
