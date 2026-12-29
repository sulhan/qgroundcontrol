#pragma once

/// \file SprayPlanner.h
/// \brief Pure C++17 spray-route engine (no Qt dependency) for agricultural spraying.
///
/// Works in a local Cartesian frame in metres (x = east, y = north). The Qt side
/// (SprayComplexItem) converts geographic coordinates to this frame and back.
///
/// Algorithm overview:
///   1. Rotate the world so spray lanes are parallel to the +y axis.
///   2. Place lanes every swathWidth metres across the field.
///   3. For each lane, intersect the lane line with the field polygon and subtract
///      keep-out zones: a band of edgeMargin along the field boundary and a band of
///      obstacleMargin around every obstacle polygon (exact Minkowski capsules).
///   4. Group lane segments into boustrophedon cells (segments in consecutive lanes
///      that overlap one-to-one) and sweep each cell in a snake pattern.
///   5. Order cells greedily (nearest entry first) and route every transit move
///      around inflated obstacle hulls with a visibility graph + Dijkstra.
///   6. Compute coverage, liquid, time and predicted refill points.

#include <string>
#include <vector>

namespace agri {

struct Vec2 {
    double x = 0.0;   ///< east [m]
    double y = 0.0;   ///< north [m]
};

using Ring = std::vector<Vec2>;   ///< Simple polygon, either winding, not closed (first != last)

struct SprayParams {
    double swathWidth     = 5.0;    ///< Effective spray width / lane spacing [m]
    double laneBearingDeg = 0.0;    ///< Compass bearing of the lanes [deg], 0 = north-south
    double edgeMargin     = 1.0;    ///< Keep-out distance from the field boundary [m]
    double obstacleMargin = 2.0;    ///< Keep-out distance around obstacles [m]
    double minSegment     = 2.0;    ///< Spray segments shorter than this are dropped [m]
    double speed          = 5.0;    ///< Spray ground speed [m/s]
    double transitSpeed   = 7.0;    ///< Transit speed, only used for time estimate [m/s]
    double doseLPerHa     = 10.0;   ///< Application rate [L/ha]
    double tankLiters     = 10.0;   ///< Usable tank volume [L]
    bool   hasEntryHint   = false;  ///< true: start the route near entryHint
    Vec2   entryHint;               ///< Preferred start area (e.g. launch / home position)
};

enum class PlanError {
    None = 0,
    FieldInvalid,     ///< Less than 3 vertices, zero area or self-intersecting
    ParamsInvalid,    ///< Non-positive swath/speed/tank, negative margins/dose, or too many lanes
    NoCoverage,       ///< Field too small after margins/obstacles: nothing to spray
};

struct PathPoint {
    Vec2 p;
    bool sprayToNext = false;   ///< true: the leg from this point to the next one is sprayed
};

struct SprayPlan {
    PlanError              error = PlanError::None;
    std::vector<PathPoint> path;            ///< Ordered route; first point = first spray start
    std::vector<Vec2>      refillPoints;    ///< Predicted points where the tank runs empty
    int    segmentCount     = 0;            ///< Number of spray segments (lane pieces)
    int    laneCount        = 0;            ///< Number of lane lines placed
    double fieldAreaM2      = 0.0;          ///< Area of the field polygon
    double coveredAreaM2    = 0.0;          ///< Sprayed length x swath width
    double sprayLengthM     = 0.0;
    double transitLengthM   = 0.0;          ///< Transit inside the plan (lane changes, detours)
    double litersRequired   = 0.0;
    double flowLPerMin      = 0.0;          ///< Required pump flow at the spray speed
    double sprayTimeS       = 0.0;
    double transitTimeS     = 0.0;
    int    refillsRequired  = 0;            ///< Refills needed after the first full tank
    bool   routingFallback  = false;        ///< true: a transit could not be routed around obstacles
};

/// Builds the spray route. Never throws; check SprayPlan::error.
SprayPlan planSpray(const Ring &field, const std::vector<Ring> &obstacles, const SprayParams &params);

/// Mission command sequence for a plan, mapped 1:1 to MAVLink mission items by the Qt side:
///   ChangeSpeed, SprayerOff, then per route point: Waypoint followed by SprayerOn where a
///   spray leg starts or SprayerOff where it ends. (ArduPilot runs DO commands that follow a
///   waypoint when that waypoint is reached, so the pump is on exactly on the spray legs.)
enum class CommandType { ChangeSpeed, SprayerOn, SprayerOff, Waypoint };

struct MissionCommand {
    CommandType type;
    Vec2        p;   ///< Only meaningful for Waypoint
};

/// Empty if the plan has an error or no route.
std::vector<MissionCommand> buildMissionCommands(const SprayPlan &plan);

/// Lane bearing [0, 180) that minimises the number of lanes (field width across the lanes).
double bestLaneBearing(const Ring &field);

/// Absolute polygon area [m^2] (shoelace).
double polygonArea(const Ring &ring);

/// true: no two non-adjacent edges intersect.
bool isSimplePolygon(const Ring &ring);

/// Human readable (Indonesian) error text for the UI.
std::string planErrorText(PlanError error);

// ---------------------------------------------------------------------------------------------
// Reading a mission back from a drone (Plan view: show where the other drones will spray)
// ---------------------------------------------------------------------------------------------

/// One mission item as held by the drone (sequence order; home not included).
struct StoredMissionItem {
    int    command      = 0;        ///< MAV_CMD
    double param1       = 0;
    bool   hasPosition  = false;    ///< item specifies a lat/lon
    double latitude     = 0;
    double longitude    = 0;
};

struct GeoPoint {
    double latitude  = 0;
    double longitude = 0;
};

/// Positions flown with the sprayer on: for every MAV_CMD_DO_SPRAYER with param1 > 0.5 the last
/// position before it (lane start) and every position after it up to the next DO_SPRAYER off
/// (lane end, turn points inside a lane). Transit to / from the field and refill legs are left
/// out. Empty when the mission has no DO_SPRAYER (not a spray mission).
std::vector<GeoPoint> sprayedPositions(const std::vector<StoredMissionItem> &items);

} // namespace agri
