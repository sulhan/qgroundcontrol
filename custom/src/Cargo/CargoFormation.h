#pragma once

/// \file CargoFormation.h
/// \brief Pure C++ geometry of the cargo formation (2-4 drones).
///
/// Every drone flies the leader's route moved by a constant north/east offset, at its own height
/// (leader + slot x height step). All routes have the same shape and length, so drones that start a
/// route together stay in formation without talking to each other; the height step keeps them apart
/// when one falls behind, on the way back and in RTL.
/// Slots (front = up), as in the VK GCS:
///     2: [2][1]      3:   [1]        4: [2][1]
///                       [2] [3]         [4][3]

#include <string>
#include <vector>

namespace cargo {

struct NE {
    double n = 0.0;
    double e = 0.0;
};

inline constexpr int kMaxFormation = 4;

/// Offsets from slot 1, rotated so that "front" points to headingDeg.
std::vector<NE> formationSlots(int count, double spacing, double headingDeg);

/// Slot index for every drone. drones[0] is the leader (slot 0); the others get the places that make
/// the sum of squared distances smallest, so their paths to the places do not cross.
std::vector<int> assignSlots(const std::vector<NE> &drones, const std::vector<NE> &places);

/// Smallest horizontal distance between the segments a1-a2 and b1-b2.
double segmentDistance(const NE &a1, const NE &a2, const NE &b1, const NE &b2);

struct FormationInput {
    std::vector<NE> homes;            ///< launch points relative to the leader's
    double spacing     = 15.0;        ///< [m]
    double heightStep  = 3.0;         ///< [m] per slot
    double headingDeg  = 0.0;
};
/// Empty if it can be flown.
std::string validateFormation(const FormationInput &in);

// ---- multi-lift (2-4 drones, one load) ----

/// Empty if the drones stand right for a lift: at least 1.6 x minDistance apart, all about as far from
/// their middle (the load), and close enough for the rope. Same rules as fc/scripts/iteragri_multilift.lua.
std::string validateLiftPlaces(const std::vector<NE> &drones, double rope, double minDistance);
/// Height of the drones above the load when the ropes are tight [m] for drones "radius" away from it
double liftRopeHeight(double rope, double radius);

// ---- drones with a mission of their own ----

struct PathPoint {
    double n = 0.0;
    double e = 0.0;
    double h = 0.0;     ///< above the common origin
};
struct PathConflict {
    bool   found    = false;
    double distance = 0.0;     ///< smallest horizontal distance [m]
    double heightA  = 0.0;     ///< heights there
    double heightB  = 0.0;
};
/// Closest place of two flight paths where they are less than minHorizontal apart and less than
/// minVertical apart in height. The first and last ignoreM of path a (around its launch place) do
/// not count: there the drones stand next to each other.
PathConflict pathConflict(const std::vector<PathPoint> &a, const std::vector<PathPoint> &b,
                          double minHorizontal, double minVertical, double ignoreM);

} // namespace cargo
