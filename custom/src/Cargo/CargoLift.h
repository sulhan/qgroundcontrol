#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QHash>
#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QStringList>
#include <QtCore/QTimer>
#include <QtCore/QVariantList>

#include "MAVLinkLib.h"

class CargoComplexItem;
class CargoFleet;
class PlanMasterController;
class Vehicle;

/// \brief Multi-lift: 2-4 multicopters carry one load, each on its own rope.
///
/// The flying is done by fc/scripts/iteragri_multilift.lua on the drones (docs/PROTOKOL_FC.md 7.5). The
/// drones have no link between them: relay() passes their positions on, so Iteragri must stay open and
/// connected to all of them. Without it they stop, hover, and after MLT_LOST seconds set the load down.
/// This class also writes the settings (MLT_ parameters), sends the operator's commands to the leader
/// and shows what the drones report (ML_ values).
///
/// QML: QGroundControl.corePlugin.cargo.lift
class CargoLift : public QObject
{
    Q_OBJECT

    // ---- live, from the drones ----
    /// a leader reports: its drones only fly together
    Q_PROPERTY(bool         active      READ active      NOTIFY stateChanged)
    Q_PROPERTY(bool         flying      READ flying      NOTIFY stateChanged)   ///< started and not finished yet
    Q_PROPERTY(bool         paused      READ paused      NOTIFY stateChanged)
    Q_PROPERTY(bool         stopped     READ stopped     NOTIFY stateChanged)   ///< standing still, for any reason
    Q_PROPERTY(int          phase       READ phase       NOTIFY stateChanged)
    Q_PROPERTY(QString      stateText   READ stateText   NOTIFY stateChanged)
    Q_PROPERTY(double       minDistance READ minDistance NOTIFY stateChanged)   ///< between two drones [m], < 0 unknown
    Q_PROPERTY(QVariantList members     READ members     NOTIFY stateChanged)   ///< [{ id, leader, text, warn }]

public:
    explicit CargoLift(CargoFleet *fleet, QObject *parent = nullptr);

    /// numbers of the script
    enum Phase { Off = 0, Arming, Takeoff, Lifting, Route, Lowering, Releasing, Climbing, Back, Landing };
    Q_ENUM(Phase)

    bool         active() const;
    bool         flying() const;
    bool         paused() const;
    bool         stopped() const;
    int          phase() const;
    QString      stateText() const;
    double       minDistance() const;
    QVariantList members() const;

    /// The drone takes part in a multi-lift now: no actions of its own
    Q_INVOKABLE bool involves(int vehicleId) const;

    /// Empty if the plan and the drones are ready for the upload
    Q_INVOKABLE QString     uploadError(QObject *planMasterController) const;
    Q_INVOKABLE QStringList uploadWarnings(QObject *planMasterController) const;
    /// Writes the MLT_ parameters of all drones. Call together with the leader's normal upload.
    Q_INVOKABLE bool        prepare(QObject *planMasterController);
    /// Drones fly on their own again (only on the ground)
    Q_INVOKABLE void        disband();
    /// The drone of this plan flies on its own from now on
    Q_INVOKABLE bool        disableFor(QObject *vehicle);

    Q_INVOKABLE void start();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void resume();
    Q_INVOKABLE void lowerHere();
    Q_INVOKABLE void bringBack();
    Q_INVOKABLE void releaseAll();
    Q_INVOKABLE void lockAll();

    void handleNamedValue(Vehicle *vehicle, const QString &name, float value);
    /// Passes a packet of the script on: the leader's to all others, the others' to the leader
    void relay(Vehicle *from, const mavlink_message_t &message);

signals:
    void stateChanged();

private:
    struct Report {
        QHash<QString, float> values;
        QElapsedTimer         age;
    };

    static CargoComplexItem *_cargoItem(PlanMasterController *pmc);
    bool             _fresh(int id) const;
    int              _leader() const;                   ///< -1 none
    double           _value(int id, const char *name, double unknown) const;
    QList<Vehicle *> _reporting() const;
    void             _command(int action);
    static void      _sendNow(Vehicle *vehicle, int command, float p1, float p2);
    void             _hello();
    static bool      _hasRtk(Vehicle *vehicle);
    static double    _leastDistance(const QList<Vehicle *> &drones);
    static bool      _set(Vehicle *vehicle, const char *name, double value);

    CargoFleet        *_fleet = nullptr;
    QHash<int, Report> _reports;
    QTimer             _timer;
    QTimer             _helloTimer;
};
