#pragma once

#include <QtCore/QHash>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QString>

class Vehicle;

/// \brief Makes no-fly zones on a drone hold in every flight mode.
///
/// Watches each connected drone. When its fence (read from the FC on connect, or just uploaded with
/// a plan) holds zones, the FC parameters from nofly::planParams() are set: fence on, polygon
/// fences, LOITER / POSHOLD stop at the fence, Dijkstra path planning for AUTO / RTL / SmartRTL /
/// GUIDED, breach action. Parameters are only changed while the drone is disarmed; in the air the
/// change waits for landing. OA_TYPE needs an FC restart, which the Fly view offers (arming is
/// refused by the FC until then: "Dijkstra OA requires reboot").
///
/// QML: QGroundControl.corePlugin.noFly
class NoFlyGuard : public QObject
{
    Q_OBJECT

    /// Bumped on any change; QML bindings read it to re-evaluate the Q_INVOKABLEs below
    Q_PROPERTY(int revision READ revision NOTIFY changed)

public:
    explicit NoFlyGuard(QObject *parent = nullptr);

    int revision() const { return _revision; }

    /// Number of fence zones on the drone (exclusion and inclusion polygons and circles)
    Q_INVOKABLE int zoneCount(QObject *vehicle) const;
    /// Text for the Fly view notice, empty when the zones are fully in force (or there are none)
    Q_INVOKABLE QString notice(QObject *vehicle) const;
    /// true: the notice asks for an FC restart (OA_TYPE was changed)
    Q_INVOKABLE bool rebootPending(QObject *vehicle) const;
    /// Restarts the FC (only when disarmed)
    Q_INVOKABLE void rebootVehicle(QObject *vehicle);

signals:
    void changed();

private:
    struct State {
        int     zones           = 0;
        bool    rebootPending   = false;   ///< OA_TYPE changed, path planner starts after a restart
        bool    rebootRequested = false;   ///< restart sent, waiting for the link to drop and return
        bool    waitingForLanding = false; ///< changes needed while armed
        bool    noPathPlanner   = false;   ///< firmware without OA_TYPE
        QPointer<Vehicle> vehicle;
    };

    void _vehicleAdded(Vehicle *vehicle);
    void _vehicleRemoved(Vehicle *vehicle);
    void _evaluate(Vehicle *vehicle);
    void _bump();
    const State *_stateFor(QObject *vehicle) const;

    QHash<int, State> _states;   ///< by MAVLink system id
    int _revision = 0;
};
