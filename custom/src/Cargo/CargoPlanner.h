#pragma once

/// \file CargoPlanner.h
/// \brief Pure C++ (no Qt) builder of the "Antar barang" (cargo delivery) command sequence.
///
/// ArduPilot executes DO commands placed after a NAV command when that NAV command
/// completes (vehicle arrives), and only then starts the next NAV command. The sequences
/// below rely on that, e.g. the winch starts lowering when the vehicle reaches hover
/// height and the following LOITER_TIME keeps it in place while the line runs out.

#include <string>
#include <vector>

namespace cargo {

enum class Method {
    LandRelease = 0,   ///< NAV_PAYLOAD_PLACE: descend until touchdown is detected, release, climb back
    Winch       = 1,   ///< hover, lower with DO_WINCH, release with DO_GRIPPER, wind the line back
    AirDrop     = 2,   ///< hover low and release with DO_GRIPPER
};

struct Params {
    double cruiseAlt       = 30.0;   ///< [m] approach / exit altitude (relative to home)
    double cruiseSpeed     = 8.0;    ///< [m/s] 0 = do not change speed
    bool   speedIsAirspeed = false;  ///< DO_CHANGE_SPEED type: true for fixed-wing / VTOL cruise
    Method method          = Method::Winch;
    double hoverAlt        = 12.0;   ///< [m] hover height over the drop point (winch / air drop)
    double winchLength     = 8.0;    ///< [m] line to release
    double winchRate       = 0.5;    ///< [m/s] release / wind rate
    double releaseWait     = 3.0;    ///< [s] hold after the release command
    double placeMaxDescent = 40.0;   ///< [m] NAV_PAYLOAD_PLACE max descent from cruise altitude
    int    gripperId       = 1;
    int    winchId         = 1;
    bool   vtolHover       = false;  ///< add DO_VTOL_TRANSITION to hover before / forward flight after
};

enum class CommandType {
    ChangeSpeed,     ///< p1 = speed type (0 air, 1 ground), p2 = speed
    Waypoint,        ///< alt = altitude
    LoiterTime,      ///< p1 = seconds, alt = altitude
    PayloadPlace,    ///< p1 = max descent, alt = altitude
    Winch,           ///< p1 = instance, p2 = action, p3 = length (negative winds), p4 = rate
    Gripper,         ///< p1 = instance, p2 = action (0 release, 1 grab)
    VtolTransition,  ///< p1 = target state (3 multicopter, 4 fixed-wing)
};

struct Command {
    CommandType type;
    double      p1  = 0.0;
    double      p2  = 0.0;
    double      p3  = 0.0;
    double      p4  = 0.0;
    double      alt = 0.0;   ///< for NAV commands; all NAV commands use the drop point position
};

// MAVLink values used in the commands (mirrored here so the planner has no MAVLink dependency)
inline constexpr int kWinchRelativeLengthControl = 1;   ///< WINCH_ACTIONS::WINCH_RELATIVE_LENGTH_CONTROL
inline constexpr int kGripperRelease             = 0;   ///< GRIPPER_ACTIONS::GRIPPER_ACTION_RELEASE
inline constexpr int kVtolStateMc                = 3;   ///< MAV_VTOL_STATE_MC
inline constexpr int kVtolStateFw                = 4;   ///< MAV_VTOL_STATE_FW
inline constexpr double kWinchMarginS            = 2.0; ///< extra hover time on top of length / rate

/// Empty string if the parameters can be flown, else an Indonesian error text.
std::string validate(const Params &p);
/// Non-fatal remarks (e.g. max descent shorter than cruise altitude).
std::string warning(const Params &p);

/// Command sequence for one delivery. Empty if validate() fails.
std::vector<Command> buildDelivery(const Params &p);

/// Seconds the winch needs for the configured length (one direction, incl. margin).
double winchTimeS(const Params &p);
/// Total hover / wait time at the drop point (s), for mission time estimates.
double hoverTimeS(const Params &p);

} // namespace cargo
