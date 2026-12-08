#pragma once

#include <QtCore/QLoggingCategory>

#include "CargoProtocol.h"
#include "MissionVehicleStatus.h"

class Vehicle;

Q_DECLARE_LOGGING_CATEGORY(CargoLog)

/// \brief Cargo telemetry (winch, gripper, optional load cell script) and commands for one vehicle.
class CargoVehicleStatus : public MissionVehicleStatus
{
    Q_OBJECT

    Q_PROPERTY(bool    winchAvailable READ winchAvailable NOTIFY valuesChanged)
    Q_PROPERTY(double  lineLength     READ lineLength     NOTIFY valuesChanged)   ///< [m], NaN = unknown
    Q_PROPERTY(double  lineSpeed      READ lineSpeed      NOTIFY valuesChanged)   ///< [m/s], + releasing
    Q_PROPERTY(double  tension        READ tension        NOTIFY valuesChanged)   ///< [kg], NaN = unknown
    Q_PROPERTY(int     winchFlags     READ winchFlags     NOTIFY valuesChanged)   ///< MAV_WINCH_STATUS_FLAG bits
    Q_PROPERTY(QString winchStateText READ winchStateText NOTIFY valuesChanged)
    Q_PROPERTY(bool    scriptAvailable READ scriptAvailable NOTIFY valuesChanged)
    Q_PROPERTY(int     cargoState     READ cargoState     NOTIFY valuesChanged)
    Q_PROPERTY(double  payloadMass    READ payloadMass    NOTIFY valuesChanged)   ///< [kg], < 0 = unknown
    Q_PROPERTY(int     hookState      READ hookState      NOTIFY valuesChanged)   ///< -1 unknown, 0 empty, 1 attached

public:
    explicit CargoVehicleStatus(Vehicle *vehicle, QObject *parent = nullptr);

    bool    winchAvailable() const  { return _winchAvailable; }
    double  lineLength() const      { return _lineLength; }
    double  lineSpeed() const       { return _lineSpeed; }
    double  tension() const         { return _tension; }
    int     winchFlags() const      { return _winchFlags; }
    QString winchStateText() const;
    bool    scriptAvailable() const { return _scriptAvailable; }
    int     cargoState() const      { return _cargoState; }
    double  payloadMass() const     { return _payloadMass; }
    int     hookState() const       { return _hookState; }

    // MissionVehicleStatus
    QString      stateText() const final;
    int          stateKind() const final;
    bool         needsAttention() const final;
    QVariantList cells() const final;
    QVariantList actions() const final;
    bool         triggerAction(const QString &actionId) final;

    static QString stateName(int state);

    void handleWinchStatus(float lineLength, float speed, float tension, unsigned int flags);
    void handleNamedValue(const QString &name, float value);

    Q_INVOKABLE void releasePayload();
    Q_INVOKABLE void grabPayload();
    /// Relative line length change: positive releases, negative winds [m].
    Q_INVOKABLE void winchRelative(double meters, double rate = 0.5);
    Q_INVOKABLE void winchStop();

signals:
    void valuesChanged();

private:
    bool    _winchAvailable  = false;
    double  _lineLength      = 0.0;
    double  _lineSpeed       = 0.0;
    double  _tension         = 0.0;
    int     _winchFlags      = 0;
    bool    _scriptAvailable = false;
    int     _cargoState      = CargoProtocol::StateIdle;
    double  _payloadMass     = -1.0;
    int     _hookState       = -1;
};
