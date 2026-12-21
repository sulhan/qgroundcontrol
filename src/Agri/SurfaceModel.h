#pragma once

/// \file SurfaceModel.h
/// \brief Sloped field surface from tracked elevation points (pure C++17, no Qt).
///
/// The Track tool records, at every point the drone is taken to, the height of the surface the
/// spray height is measured from (crop / canopy / ground under the downward radar) relative to
/// home. SurfaceModel turns those samples into a surface over the whole field:
///   - a least-squares plane (exact for a uniform slope), slopes kept to the direction the samples
///     span (one or two samples give a flat or single-direction slope instead of a wild fit)
///   - plus inverse-distance-weighted residuals, so the surface passes exactly through every
///     sample (ridges / hollows between corners follow the recorded points)
///   - samples closer than 1.5 m to each other (automatic recording, passing the same spot twice)
///     are averaged first, so radar noise there does not make a spike
/// densifyForSurface() then adds route points so the straight 3D legs between waypoints stay
/// within a tolerance of that surface.

#include "SprayPlanner.h"

#include <cstddef>
#include <vector>

namespace agri {

struct ElevationSample {
    Vec2   p;
    double z = 0.0;   ///< surface height relative to home [m]
};

class SurfaceModel
{
public:
    SurfaceModel() = default;
    explicit SurfaceModel(std::vector<ElevationSample> samples);

    bool   valid() const { return !_samples.empty(); }
    /// Surface height at p [m]
    double at(const Vec2 &p) const;
    /// Steepest slope of the fitted plane [deg]
    double slopeDeg() const;
    /// Compass direction the plane rises towards [deg], 0 = north
    double uphillBearingDeg() const;
    double minSample() const { return _minZ; }
    double maxSample() const { return _maxZ; }
    const std::vector<ElevationSample> &samples() const { return _samples; }

private:
    double _plane(const Vec2 &p) const;

    std::vector<ElevationSample> _samples;
    std::vector<double>          _residual;
    Vec2   _center;
    double _a = 0.0;   ///< plane height at the centroid
    double _b = 0.0;   ///< dz/dx (east)
    double _c = 0.0;   ///< dz/dy (north)
    double _minZ = 0.0;
    double _maxZ = 0.0;
};

/// Adds points on the legs of path so that, flying straight between consecutive points at
/// surface + constant height, the drone stays within tolM of surface + height. Added points take
/// sprayToNext of the leg they split (the sprayer stays on through a lane). maxDepth limits the
/// halvings per leg (2^maxDepth pieces).
std::vector<PathPoint> densifyForSurface(const std::vector<PathPoint> &path, const SurfaceModel &surface,
                                         double tolM = 0.25, int maxDepth = 6);

/// densifyForSurface() with a limit on the points it adds: while more than maxAdded points would
/// be added, the tolerance is doubled (up to 5 times). usedTolM gets the tolerance used.
std::vector<PathPoint> densifyForSurfaceBudget(const std::vector<PathPoint> &path, const SurfaceModel &surface,
                                               double tolM, size_t maxAdded, double *usedTolM = nullptr);

/// Samples closer than radiusM to an earlier group are averaged into it (position and height)
std::vector<ElevationSample> mergeCloseSamples(const std::vector<ElevationSample> &samples, double radiusM);

/// Largest |surface - straight leg| over the legs of path, sampled every stepM [m]
double maxSurfaceDeviation(const std::vector<PathPoint> &path, const SurfaceModel &surface, double stepM = 0.5);

} // namespace agri
