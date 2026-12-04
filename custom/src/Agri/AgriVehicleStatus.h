#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QLoggingCategory>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QTimer>
#include <QtPositioning/QGeoCoordinate>

#include "AgriProtocol.h"

class Vehicle;

Q_DECLARE_LOGGING_CATEGORY(AgriLog)

/// \brief Agri telemetry and commands for one connected vehicle.
///
/// Fed with NAMED_VALUE_FLOAT messages by AgriManager. One instance per vehicle so the
/// fleet panel can show every drone side by side.
class AgriVehicleStatus : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QObject       *vehicle              READ vehicleObject        CONSTANT)
    Q_PROPERTY(int            vehicleId            READ vehicleId            CONSTANT)
    Q_PROPERTY(bool           telemetryAvailable   READ telemetryAvailable   NOTIFY telemetryAvailableChanged)
    Q_PROPERTY(int            state                READ state                NOTIFY stateChanged)
    Q_PROPERTY(QString        stateText            READ stateText            NOTIFY stateChanged)
    Q_PROPERTY(double         tankLiters           READ tankLiters           NOTIFY valuesChanged)
    Q_PROPERTY(double         tankCapacity         READ tankCapacity         NOTIFY valuesChanged)
    Q_PROPERTY(double         tankPercent          READ tankPercent          NOTIFY valuesChanged)   ///< -1 = unknown
    Q_PROPERTY(double         flowLpm              READ flowLpm              NOTIFY valuesChanged)
    Q_PROPERTY(bool           floatKnown           READ floatKnown           NOTIFY valuesChanged)
    Q_PROPERTY(bool           floatHasLiquid       READ floatHasLiquid       NOTIFY valuesChanged)
    Q_PROPERTY(double         obstacleDistance     READ obstacleDistance     NOTIFY valuesChanged)   ///< -1 = none
    Q_PROPERTY(double         areaHa               READ areaHa               NOTIFY valuesChanged)
    Q_PROPERTY(int            breakpointWp         READ breakpointWp         NOTIFY breakpointChanged)
    Q_PROPERTY(bool           hasBreakpoint        READ hasBreakpoint        NOTIFY breakpointChanged)
    Q_PROPERTY(QGeoCoordinate breakpointCoordinate READ breakpointCoordinate NOTIFY breakpointChanged)
    Q_PROPERTY(bool           canResume            READ canResume            NOTIFY stateChanged)
    Q_PROPERTY(bool           needsAttention       READ needsAttention       NOTIFY stateChanged)

public:
    explicit AgriVehicleStatus(Vehicle *vehicle, QObject *parent = nullptr);

    enum State {
        Idle       = AgriProtocol::StateIdle,
        Spraying   = AgriProtocol::StateSpraying,
        Paused     = AgriProtocol::StatePaused,
        TankEmpty  = AgriProtocol::StateTankEmpty,
        Returning  = AgriProtocol::StateReturning,
        LandedWait = AgriProtocol::StateLandedWait,
        Ready      = AgriProtocol::StateReady,
        Resuming   = AgriProtocol::StateResuming,
        Done       = AgriProtocol::StateDone,
        Fault      = AgriProtocol::StateFault,
    };
    Q_ENUM(State)

    Vehicle *vehicle() const;
    QObject *vehicleObject() const;
    int     vehicleId() const { return _vehicleId; }
    bool    telemetryAvailable() const { return _telemetryAvailable; }
    int     state() const { return _state; }
    QString stateText() const { return stateName(_state); }
    double  tankLiters() const { return _tankLiters; }
    double  tankCapacity() const { return _tankCapacity; }
    double  tankPercent() const;
    double  flowLpm() const { return _flowLpm; }
    bool    floatKnown() const { return _floatKnown; }
    bool    floatHasLiquid() const { return _floatHasLiquid; }
    double  obstacleDistance() const { return _obstacleDistance; }
    double  areaHa() const { return _areaHa; }
    int     breakpointWp() const { return _breakpointWp; }
    bool    hasBreakpoint() const { return _breakpointWp >= 0; }
    QGeoCoordinate breakpointCoordinate() const { return _breakpointCoord; }
    bool    canResume() const { return _telemetryAvailable && (_state == Ready); }
    bool    needsAttention() const;

    /// Indonesian label for a state value.
    static QString stateName(int state);

    /// Called by AgriManager for every NAMED_VALUE_FLOAT from this vehicle.
    void handleNamedValue(const QString &name, float value);

    Q_INVOKABLE void resume();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void returnToRefill();
    Q_INVOKABLE void clearBreakpoint();

signals:
    void telemetryAvailableChanged(bool available);
    void stateChanged();
    void valuesChanged();
    void breakpointChanged();

private slots:
    void _checkTimeout();

private:
    void _sendAction(AgriProtocol::Action action);
    void _setState(int state);

    QPointer<Vehicle> _vehicle;
    int               _vehicleId          = 0;
    bool              _telemetryAvailable = false;
    int               _state              = Idle;
    double            _tankLiters         = 0.0;
    double            _tankCapacity       = 0.0;
    double            _flowLpm            = 0.0;
    bool              _floatKnown         = false;
    bool              _floatHasLiquid     = false;
    double            _obstacleDistance   = -1.0;
    double            _areaHa             = 0.0;
    int               _breakpointWp       = -1;
    QGeoCoordinate    _breakpointCoord;
    QElapsedTimer     _lastRx;
    QTimer            _timeoutTimer;
};
