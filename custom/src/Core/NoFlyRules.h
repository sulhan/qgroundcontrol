#pragma once

#include <QtCore/QMap>
#include <QtCore/QString>

#include <vector>

/// \brief No-fly zones (zona larangan) as the flight controller enforces them.
///
/// The spray planner already keeps the spray route out of the zones. To keep every other flight
/// path out too (RTL / SmartRTL for a refill, GUIDED to the breakpoint, "go here", manual LOITER),
/// the zones go to the FC as fence exclusion polygons and the FC is set up to respect them:
///   - planFenceSync(): which geofence polygons to add / remove so the plan's fence always holds
///     the current zones (uploaded with the mission).
///   - planParams(): ArduCopter parameters that make the fence apply in every flight mode.
/// Pure functions (Qt Core only), unit tested in test/NoFlyRulesTest.cc.
namespace nofly {

struct LatLon {
    double lat = 0.0;
    double lon = 0.0;
};
using Ring = std::vector<LatLon>;

/// Same polygon: same vertex count and the same vertices in the same order, within tolDeg
/// (2e-7 deg ~ 2 cm, tolerant of the 1e-7 deg integers of a fence read back from the FC).
bool sameRing(const Ring &a, const Ring &b, double tolDeg = 2e-7);

struct FencePolygon {
    bool inclusion = false;
    Ring ring;
};

struct FenceSync {
    std::vector<int>  removeIndices;   ///< geofence polygon indices to delete, ascending
    std::vector<Ring> add;             ///< zones to append as exclusion polygons
    bool empty() const { return removeIndices.empty() && add.empty(); }
};

/// Keeps the geofence exclusion polygons equal to the spray plan's zones.
///  - fence:          polygons now in the plan's geofence
///  - previousMirror: zone shapes written to the fence last time
///  - zones:          zone shapes now in the spray plan (rings with < 3 vertices are ignored)
/// A fence polygon that mirrors an old zone shape and is not a current zone is removed; a
/// current zone missing from the fence is added. Polygons drawn in the GeoFence editor stay.
/// Running it again on its own result changes nothing (no false "unsaved changes").
FenceSync planFenceSync(const std::vector<FencePolygon> &fence,
                        const std::vector<Ring> &previousMirror,
                        const std::vector<Ring> &zones);

// ---------------------------------------------------------------------------------------------
// FC parameters (ArduCopter 4.x)

/// FENCE_TYPE bits
constexpr int kFenceAltMax  = 1;
constexpr int kFenceCircle  = 2;
constexpr int kFencePolygon = 4;   ///< inclusion / exclusion polygons and circles
/// AVOID_ENABLE bit 0: LOITER / POSHOLD stop (or slide) at the fence
constexpr int kAvoidUseFence = 1;
/// GUID_OPTIONS bit 6: GUIDED position targets use waypoint navigation, i.e. path planning
constexpr int kGuidedUseWpNav = 64;

struct ParamChange {
    QString name;
    int     from = 0;
    int     to   = 0;
};

struct ParamPlan {
    std::vector<ParamChange> changes;   ///< in the order to send them
    bool rebootNeeded = false;          ///< OA_TYPE changed: ArduPilot starts the path planner at boot only
    QStringList missing;                ///< needed parameters this firmware does not have
};

/// Changes that make fence zones hold in every flight mode. current: parameter values by name;
/// a name that is absent is not on the FC. Values the user chose are kept where they already
/// protect the zones (e.g. FENCE_ACTION 4 "Brake or Land" stays, only 0 "Report only" changes).
///  - FENCE_TYPE   + polygon bit. When the fence was off, its circle (FENCE_RADIUS around home,
///                  300 m by default) is dropped: it was not in force and would cut big fields.
///  - FENCE_ACTION 0 -> 1 (RTL or Land): a breach (manual modes) leaves the zone.
///  - FENCE_ENABLE -> 1
///  - AVOID_ENABLE + bit 0: LOITER / POSHOLD stop at the zone edge.
///  - GUID_OPTIONS + bit 6: GUIDED ("go here", resume to the breakpoint) uses path planning.
///  - OA_TYPE      0 -> 2 (Dijkstra), 1 (BendyRuler) -> 3 (Dijkstra + BendyRuler): AUTO, RTL,
///                  SmartRTL and GUIDED route around the zones. Needs an FC restart.
ParamPlan planParams(const QMap<QString, int> &current);

/// One line per change, e.g. "OA_TYPE 0 -> 2"
QString describe(const ParamPlan &plan);

} // namespace nofly
