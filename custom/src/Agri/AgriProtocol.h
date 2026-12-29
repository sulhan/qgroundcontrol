#pragma once

/// \file AgriProtocol.h
/// \brief MAVLink contract between this GCS and the agri Lua script on the flight controller.
///
/// Full description for the FC side: docs/PROTOKOL_FC.md. Keep both files in sync.
///
/// FC -> GCS : NAMED_VALUE_FLOAT (#251), names below (max 10 chars), 2-5 Hz.
/// GCS -> FC : COMMAND_LONG MAV_CMD_USER_1 (31010), param1 = Action. The script must
///             answer with COMMAND_ACK (ACCEPTED / DENIED / TEMPORARILY_REJECTED).

namespace AgriProtocol {

// ---- Telemetry names (NAMED_VALUE_FLOAT.name) ----------------------------------
inline constexpr const char *kNameState     = "AG_STATE";   ///< State enum below
inline constexpr const char *kNameTank      = "AG_TANK";    ///< Liquid remaining [L]
inline constexpr const char *kNameTankCap   = "AG_TCAP";    ///< Tank capacity [L]
inline constexpr const char *kNameFlow      = "AG_FLOW";    ///< Measured flow [L/min]
inline constexpr const char *kNameFloat     = "AG_FLT";     ///< Float switch: 1 = liquid present, 0 = empty
inline constexpr const char *kNameBreakWp   = "AG_BKWP";    ///< Resume waypoint index, -1 = no breakpoint
inline constexpr const char *kNameObstacle  = "AG_OBST";    ///< Obstacle distance in travel direction [m], -1 = none
inline constexpr const char *kNameGround    = "AG_GND";     ///< Height above ground / crop from the downward radar [m], -1 = no radar
inline constexpr const char *kNameArea      = "AG_HA";      ///< Area sprayed in this mission [ha]
inline constexpr const char *kNameRadarLift = "AG_ROFF";    ///< Radar guard: height the FC lifts the route by now [m], 0 = none
// script v1.9 (Aircraft > Kalibrasi)
inline constexpr const char *kNameFloatRaw  = "AG_FLTV";    ///< Float sensor input as read: V (analog) or 0/1 (GPIO); not sent = no input
inline constexpr const char *kNameVolume    = "AG_VOL";     ///< Liquid counted since the script started [L], only goes up
inline constexpr const char *kNamePump      = "AG_PUMP";    ///< Pump test: seconds left, 0 = off

// ---- Mission item read by the script ------------------------------------------------
/// MAV_CMD_DO_SEND_SCRIPT_MESSAGE (217) with param1 = kRadarGuardMsgId, param2 = minimum height
/// above crop / ground for the downward radar [m] (0 = guard off). "Ikuti track" plans carry it
/// right after DO_CHANGE_SPEED; the script lifts the route (position controller offset) while the
/// radar reads less.
inline constexpr int kMavCmdScriptMessage = 217;
inline constexpr int kRadarGuardMsgId     = 7300;

// ---- Agri state machine on the FC ------------------------------------------------
enum State {
    StateIdle       = 0,   ///< No spray mission running
    StateSpraying   = 1,
    StatePaused     = 2,   ///< Brake/hold: obstacle or pilot pause
    StateTankEmpty  = 3,   ///< Empty detected, breakpoint saved
    StateReturning  = 4,   ///< Flying to the refill point
    StateLandedWait = 5,   ///< Landed, waiting for refill / battery swap
    StateReady      = 6,   ///< Refilled, waiting for RESUME from the GCS
    StateResuming   = 7,   ///< Taking off and flying back to the breakpoint
    StateDone       = 8,   ///< Spray mission completed
    StateFault      = 9,   ///< Sensor fault (e.g. float vs flow mismatch)
    StateCount
};

// ---- Commands (COMMAND_LONG MAV_CMD_USER_1, param1) -------------------------------
enum Action {
    ActionResume          = 1,   ///< Take off (if landed), fly to breakpoint, continue AUTO
    ActionPause           = 2,   ///< Brake / hold position, spray off
    ActionReturnRefill    = 3,   ///< Save breakpoint now and return to refill point
    ActionClearBreakpoint = 4,   ///< Forget the saved breakpoint
    ActionPumpTest        = 5,   ///< param2 seconds (0 = stop), param3 output % (5..100); disarmed only (script v1.9)
};

inline constexpr int kTelemetryTimeoutMs = 3000;   ///< No agri telemetry for this long -> data stale

} // namespace AgriProtocol
