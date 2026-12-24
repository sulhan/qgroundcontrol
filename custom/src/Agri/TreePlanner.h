#pragma once

/// \file TreePlanner.h
/// \brief Spraying tree by tree (oil palm): route and mission commands (pure C++17, no Qt).
///
/// Every tree has a position, the flight height above home over it (the tree's drone height) and a
/// dose in litres. Per tree the mission flies to the tree, switches the sprayer on, hovers for
/// dose / hover-flow seconds (NAV_LOITER_TIME, whole seconds as ArduPilot stores them) and
/// switches the sprayer off. The Qt side (TreeSprayComplexItem) maps the commands 1:1 to MAVLink.

#include "SprayPlanner.h"

#include <string>
#include <vector>

namespace agri {

struct Tree {
    Vec2   p;
    double flightAlt = 0.0;   ///< height above home to hover at [m]
    double doseL     = 0.0;   ///< liquid for this tree [L]
};

struct TreeParams {
    double hoverFlowLpm = 2.0;    ///< pump flow while hovering (ArduPilot SPRAY_PUMP_MIN) [L/min]
    double speed        = 5.0;    ///< speed between trees [m/s]
    double tankLiters   = 10.0;
    double stopOverheadS = 4.0;   ///< slowing down + settling over each tree (time estimate) [s]
    bool   hasStart     = false;  ///< start / home position known (distance, time, ordering)
    Vec2   start;
};

enum class TreePlanError {
    None = 0,
    NoTrees,
    ParamsInvalid,   ///< non-positive flow, speed or tank, negative dose
};

enum class TreeCmdType { ChangeSpeed, SprayerOff, Waypoint, SprayerOn, Hover };

struct TreeCommand {
    TreeCmdType type;
    int    tree      = -1;      ///< index into the tree list (Waypoint, SprayerOn, Hover, SprayerOff)
    Vec2   p;                   ///< Waypoint / Hover position
    double flightAlt = 0.0;     ///< Waypoint / Hover height above home [m]
    int    seconds   = 0;       ///< Hover: spray time [s]
};

struct TreePlan {
    TreePlanError            error = TreePlanError::None;
    std::vector<TreeCommand> commands;
    std::vector<int>         sprayS;           ///< spray seconds per tree (input order)
    std::vector<double>      appliedL;         ///< liquid per tree after rounding to whole seconds
    std::vector<int>         refillBefore;     ///< trees (input index) the tank is expected to run empty on
    double litersRequired  = 0.0;
    int    refillsRequired = 0;
    double sprayTimeS      = 0.0;
    double transitTimeS    = 0.0;              ///< incl. stop overhead per tree
    double distanceM       = 0.0;              ///< start -> trees -> start (start known), else between trees
};

/// Spray seconds for a dose: dose / flow, whole seconds, at least 1 (0 dose -> 0)
int sprayDurationS(double doseL, double hoverFlowLpm);

TreePlan planTrees(const std::vector<Tree> &trees, const TreeParams &params);

/// Short visiting order: nearest neighbour from the start (or the first tree), then 2-opt.
/// Returns indices into points.
std::vector<int> orderTrees(const std::vector<Vec2> &points, bool hasStart, const Vec2 &start);

/// Indonesian error text for the UI
std::string treePlanErrorText(TreePlanError error);

} // namespace agri
