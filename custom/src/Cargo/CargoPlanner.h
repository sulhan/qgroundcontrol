#pragma once

/// \file CargoPlanner.h
/// \brief Pure C++ (no Qt) builder of the "Antar barang" (cargo delivery) mission.
///
/// The route is a list of stops; each stop has an action (fly past, or one of four ways to
/// deliver). AB mode is a route with one stop (B). ArduPilot executes DO commands placed after
/// a NAV command when that NAV command completes, and only then starts the next NAV command.
/// The sequences below rely on that. They were flown in ArduCopter 4.6.3 SITL
/// (test/sitl/cargo_sitl.py).
///
/// ArduCopter facts used here (4.6.3 source):
///  - DO_WINCH with WINCH_RELATIVE_LENGTH_CONTROL ignores its rate: the line runs at
///    WINCH_RATE_MAX and slows down near the end (P controller, WINCH_POS_P).
///  - After NAV_LAND without a following takeoff the vehicle disarms and the mission stops: a
///    DO_GRIPPER after it never runs. Landing deliveries therefore use NAV_PAYLOAD_PLACE (releases on
///    touchdown, climbs back). For "finish on the ground" the mission ends with NAV_LAND and the
///    app releases the gripper once the vehicle has landed and disarmed.

#include <string>
#include <vector>

namespace cargo {

/// What happens at a stop. Stored in plan files: do not renumber.
enum class Action {
    Pass       = 0,   ///< fly past
    AtWaypoint = 1,   ///< release at route height
    LowRelease = 2,   ///< descend to releaseHeight above the ground, release, climb back
    Land       = 3,   ///< descend to touchdown, release
    Winch      = 4,   ///< hover at winchHeight above the ground, lower with the winch, wind back
};
inline constexpr int kActionCount = 5;

enum class EndAction {
    Return = 0,   ///< return to launch and land
    Finish = 1,   ///< stay at the last stop: hover, or landed when its action is Land
};

enum class Hook {
    SelfRelease = 0,   ///< hook at the line end opens when the line goes slack; the gripper on the
                       ///< airframe (if any) only locks the payload in flight and opens first
    LineGripper = 1,   ///< the gripper is at the line end and opens once the payload is down
};

struct Stop {
    Action action = Action::Pass;
    double alt    = 30.0;   ///< [m] route height above home
    double ground = 0.0;    ///< [m] ground height at the stop above home ground (negative = lower)
};

struct Params {
    double    speed           = 5.0;    ///< [m/s] 0 = leave the vehicle's speed
    bool      speedIsAirspeed = false;  ///< fixed-wing / VTOL cruise
    double    releaseHeight   = 5.0;    ///< [m above the ground at the stop] LowRelease
    double    winchHeight     = 8.0;    ///< [m above the ground at the stop] hover height for the winch
    double    winchSlack      = 0.5;    ///< [m] line released beyond winchHeight (payload surely down)
    double    winchRate       = 0.5;    ///< [m/s] must equal WINCH_RATE_MAX
    double    winchPosP       = 1.0;    ///< WINCH_POS_P
    Hook      hook            = Hook::SelfRelease;
    double    releaseWait     = 3.0;    ///< [s] hover after the release
    EndAction end             = EndAction::Return;
    bool      vtolHover       = false;  ///< DO_VTOL_TRANSITION around every delivery
    bool      formUp          = false;  ///< formation: gather above the launch point and wait there, wait
                                        ///< for each other after every delivery, return together.
                                        ///< Waiting = NAV_LOITER_UNLIM; CargoFleet moves all drones on
    double    altOffset       = 0.0;    ///< [m] added to route heights (formation height step). Release,
                                        ///< landing and winch heights are not changed
};

enum class CommandType {
    ChangeSpeed,     ///< p1 = speed type (0 air, 1 ground), p2 = speed
    Waypoint,        ///< p1 = hold [s], alt
    LoiterTime,      ///< p1 = seconds, alt
    LoiterUnlimited, ///< alt
    PayloadPlace,    ///< p1 = max descent, alt
    Land,
    ReturnToLaunch,
    Winch,           ///< p1 = instance, p2 = action, p3 = length (negative winds), p4 = rate
    Gripper,         ///< p1 = instance, p2 = action (0 release, 1 grab)
    VtolTransition,  ///< p1 = target state (3 multicopter, 4 fixed-wing)
};

struct Command {
    CommandType type;
    int         stop = -1;   ///< index of the stop giving lat/lon; kAtHome = launch point; -1 = no position
    double      p1   = 0.0;
    double      p2   = 0.0;
    double      p3   = 0.0;
    double      p4   = 0.0;
    double      alt  = 0.0;
};
inline constexpr int kAtHome = -2;

// MAVLink values (mirrored: the planner has no MAVLink dependency)
inline constexpr int kWinchRelativeLengthControl = 1;
inline constexpr int kGripperRelease             = 0;
inline constexpr int kVtolStateMc                = 3;
inline constexpr int kVtolStateFw                = 4;

inline constexpr double kSettleS       = 2.0;    ///< hold at a delivery waypoint before the next step
inline constexpr double kPlaceMarginM  = 15.0;   ///< NAV_PAYLOAD_PLACE may descend this far below the expected ground
inline constexpr double kMaxAltM       = 120.0;

bool isDelivery(Action a);
int  deliveryCount(const std::vector<Stop> &stops);

/// Empty if the route can be flown, else an Indonesian error text.
std::string validate(const std::vector<Stop> &stops, const Params &p);
/// Remarks that do not block the upload, one per line.
std::vector<std::string> warnings(const std::vector<Stop> &stops, const Params &p);

/// Whole route. Empty if validate() fails.
std::vector<Command> buildRoute(const std::vector<Stop> &stops, const Params &p);

/// Line released at a winch stop [m].
double winchLengthM(const Params &p);
/// Seconds ArduPilot needs to run the line out or in, incl. margin.
double winchTimeS(const Params &p);
/// Seconds spent at a stop on top of flying past it.
double stopTimeS(const Stop &s, const Params &p);

/*---------------------------------------------------------------------------*/
// What the vehicle is doing, from the mission it holds (no FC script needed)

/// Mission item as stored on the vehicle (MAVLink command numbers)
struct ItemView {
    int    command = 0;
    double p2      = 0.0;
    double p3      = 0.0;
};

enum class Stage {
    Idle, Takeoff, Gathering, Enroute, Placing, Lowering, Released, Winding, Landing, Returning
};

struct Progress {
    Stage stage     = Stage::Idle;
    int   delivered = 0;   ///< deliveries completed before the current item
    int   total     = 0;
};

/// Item indexes whose completion ends a delivery.
std::vector<int> deliveryItems(const std::vector<ItemView> &items);
/// index = current NAV item (MISSION_CURRENT)
Progress progressAt(const std::vector<ItemView> &items, int index);

} // namespace cargo
