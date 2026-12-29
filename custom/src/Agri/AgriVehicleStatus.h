#pragma once

#include <QtCore/QLoggingCategory>
#include <QtPositioning/QGeoCoordinate>

#include "AgriProtocol.h"
#include "MissionVehicleStatus.h"

class Vehicle;

Q_DECLARE_LOGGING_CATEGORY(AgriLog)

/// \brief Agri telemetry and commands for one connected vehicle.
///
/// Fed with NAMED_VALUE_FLOAT AG_* messages by AgriManager. One instance per vehicle so the
/// fleet panel can show every drone side by side. The generic MissionVehicleStatus
/// properties (stateText, cells, actions) drive the profile-agnostic Fly view.
class AgriVehicleStatus : public MissionVehicleStatus
{
    Q_OBJECT

    Q_PROPERTY(int            state                READ state                NOTIFY stateChanged)
    Q_PROPERTY(double         tankLiters           READ tankLiters           NOTIFY valuesChanged)
    Q_PROPERTY(double         tankCapacity         READ tankCapacity         NOTIFY valuesChanged)
    Q_PROPERTY(double         tankPercent          READ tankPercent          NOTIFY valuesChanged)   ///< -1 = unknown
    Q_PROPERTY(double         flowLpm              READ flowLpm              NOTIFY valuesChanged)
    Q_PROPERTY(bool           floatKnown           READ floatKnown           NOTIFY valuesChanged)
    Q_PROPERTY(bool           floatHasLiquid       READ floatHasLiquid       NOTIFY valuesChanged)
    /// Forward radar [m], -1 = none. AG_OBST from the script, otherwise ArduPilot's own
    /// DISTANCE_SENSOR (orientation NONE: forward rangefinder or the proximity sector ahead).
    Q_PROPERTY(double         obstacleDistance     READ obstacleDistance     NOTIFY valuesChanged)
    /// Script v1.9 (calibration): float input as read (V or 0/1), -1 = none / unknown
    Q_PROPERTY(double         floatRaw             READ floatRaw             NOTIFY valuesChanged)
    /// Script v1.9: liquid counted by the flow sensor since the script started [L], -1 = unknown
    Q_PROPERTY(double         volumeLiters         READ volumeLiters         NOTIFY valuesChanged)
    /// Script v1.9: pump test seconds left, 0 = off
    Q_PROPERTY(double         pumpSeconds          READ pumpSeconds          NOTIFY valuesChanged)
    /// Height above ground / crop from the downward radar [m], -1 = unknown. AG_GND from the script,
    /// otherwise ArduPilot's own DISTANCE_SENSOR (orientation PITCH_270).
    Q_PROPERTY(double         groundDistance       READ groundDistance       NOTIFY valuesChanged)
    Q_PROPERTY(double         areaHa               READ areaHa               NOTIFY valuesChanged)
    Q_PROPERTY(int            breakpointWp         READ breakpointWp         NOTIFY breakpointChanged)
    Q_PROPERTY(bool           hasBreakpoint        READ hasBreakpoint        NOTIFY breakpointChanged)
    Q_PROPERTY(QGeoCoordinate breakpointCoordinate READ breakpointCoordinate NOTIFY breakpointChanged)
    Q_PROPERTY(bool           canResume            READ canResume            NOTIFY stateChanged)
    /// Last FC status texts about scripting (Lua errors, "AGR: ..." messages), newest last.
    /// Shown in Aircraft > Sistem semprot to diagnose a script that does not run.
    Q_PROPERTY(QStringList    scriptLog            READ scriptLog            NOTIFY scriptLogChanged)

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

    int     state() const { return _state; }
    double  tankLiters() const { return _tankLiters; }
    double  tankCapacity() const { return _tankCapacity; }
    double  tankPercent() const;
    double  flowLpm() const { return _flowLpm; }
    bool    floatKnown() const { return _floatKnown; }
    bool    floatHasLiquid() const { return _floatHasLiquid; }
    double  obstacleDistance() const;
    double  floatRaw() const { return _floatRaw; }
    double  volumeLiters() const { return _volumeLiters; }
    double  pumpSeconds() const { return _pumpSeconds; }
    double  groundDistance() const;
    double  areaHa() const { return _areaHa; }
    /// Spray area of the plan the drone holds [ha], -1 unknown (set by CustomPlugin from PlanStore)
    Q_INVOKABLE void setPlannedArea(double ha);
    int     breakpointWp() const { return _breakpointWp; }
    bool    hasBreakpoint() const { return _breakpointWp >= 0; }
    QGeoCoordinate breakpointCoordinate() const { return _breakpointCoord; }
    bool    canResume() const { return telemetryAvailable() && (_state == Ready); }
    QStringList scriptLog() const { return _scriptLog; }

    // MissionVehicleStatus
    QString      stateText() const final;
    int          stateKind() const final;
    bool         needsAttention() const final;
    QString      progressText() const final;
    QVariantList cells() const final;
    QVariantList actions() const final;
    QString      primaryActionId() const final;
    bool         missionStartAllowed() const final;
    QString      waitText() const final;
    void         planReplaced() final;
    bool         triggerAction(const QString &actionId) final;

    /// Indonesian label for a state value.
    static QString stateName(int state);

    /// Called by AgriManager for every AG_* NAMED_VALUE_FLOAT from this vehicle.
    void handleNamedValue(const QString &name, float value);

    /// Called by AgriManager for every STATUSTEXT from the autopilot; keeps the scripting ones.
    void handleStatusText(const QString &text);

    /// true if the FC text is about scripting / the agri script
    static bool isScriptText(const QString &text);

    Q_INVOKABLE void resume();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void returnToRefill();
    Q_INVOKABLE void clearBreakpoint();
    /// Pump test (calibration): run the pump for seconds at percent output; seconds 0 = stop.
    /// The FC refuses it while armed. Needs script v1.9.
    Q_INVOKABLE void pumpTest(double seconds, double percent);

signals:
    void stateChanged();
    void valuesChanged();
    void breakpointChanged();
    void scriptLogChanged();

private:
    void _sendAction(AgriProtocol::Action action);
    void _setState(int state);
    bool _canPause() const;
    bool _canRefill() const;
    bool _canClearBreakpoint() const;

    int            _state            = Idle;
    double         _tankLiters       = 0.0;
    double         _tankCapacity     = 0.0;
    double         _flowLpm          = 0.0;
    bool           _floatKnown       = false;
    bool           _floatHasLiquid   = false;
    double         _obstacleDistance = -1.0;
    double         _groundDistance   = -1.0;   ///< AG_GND
    double         _floatRaw         = -1.0;   ///< AG_FLTV
    double         _volumeLiters     = -1.0;   ///< AG_VOL
    double         _pumpSeconds      = 0.0;    ///< AG_PUMP
    double         _radarLift        = 0.0;    ///< AG_ROFF: radar guard lifts the route by this [m]
    double         _areaHa           = 0.0;
    double         _plannedAreaHa    = -1.0;   ///< plan on the drone, from PlanStore
    int            _breakpointWp     = -1;
    QGeoCoordinate _breakpointCoord;
    QStringList    _scriptLog;
};
