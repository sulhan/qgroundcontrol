#pragma once

/// \file SurfaceModel.h
/// \brief Sloped field surface from the saved elevation points (pure C++17, no Qt).
///
/// Track saves, at every corner the drone is taken to (and at each "Titik tinggi"), the height of
/// the surface the spray height is measured from, relative to home. Only those saved points are
/// used, and the surface is LINEAR between them:
///   - the points are triangulated (Delaunay); inside each triangle the surface is the flat plane
///     through its three points. Four corners on one slope (e.g. two low at 3 m, two high at
///     20 m) give one plane: every lane rises in a straight line. Four corners not on one plane
///     give two flat triangles meeting at a diagonal.
///   - at every saved point the surface has exactly that point's height
///   - outside the triangles (a lane end past the outermost points) the slope of the nearest
///     triangle continues, but never below the height of the nearest point on the outer edge
///     (going uphill the slope goes on, going downhill the height stays: never lower than measured)
///   - one point: flat; two points or points on one line: linear along that line, flat across it
///     (past the end points the same rule as outside the triangles)
///   - points closer than 1.5 m to each other (Tambah titik pressed twice) are averaged
/// The spray route uses the surface only at its own points (lane ends, turns, detours): every lane
/// is one straight leg. densifyForSurface() can add the points where a leg passes into a triangle
/// with another slope (not used for the route any more: a waypoint inside a lane makes the copter
/// slow down there).

#include "SprayPlanner.h"

#include <array>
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
    /// Surface height at p [m], linear between the saved points
    double at(const Vec2 &p) const;
    /// Steepest slope of the best-fit plane through the points [deg] (overall slope of the field)
    double slopeDeg() const;
    /// Compass direction the best-fit plane rises towards [deg], 0 = north
    double uphillBearingDeg() const;
    double minSample() const { return _minZ; }
    double maxSample() const { return _maxZ; }
    const std::vector<ElevationSample> &samples() const { return _samples; }
    /// Triangles between the points (indices into samples()), counter-clockwise. Empty with fewer
    /// than 3 points or when all points lie on one line.
    const std::vector<std::array<int, 3>> &triangles() const { return _tris; }
    /// Parameters t in (0, 1), ascending, where the leg a -> b passes a line the surface bends at
    /// (triangle edges; for points on one line: across a point)
    std::vector<double> breaks(const Vec2 &a, const Vec2 &b) const;

private:
    void   _triangulate();
    double _lineAt(const Vec2 &q) const;       ///< q relative to _center
    double _outsideAt(const Vec2 &q) const;
    double _planeAt(int tri, const Vec2 &q) const;

    std::vector<ElevationSample>     _samples;
    std::vector<Vec2>                _pts;                 ///< sample positions relative to _center
    std::vector<std::array<int, 3>>  _tris;
    std::vector<std::array<double, 3>> _triPlane;          ///< z = c0 + c1 * x + c2 * y per triangle
    std::vector<std::array<int, 2>>  _edges;               ///< every triangle edge once
    std::vector<std::array<int, 2>>  _outerEdges;          ///< edges with one triangle (the outline)
    std::vector<int> _lineOrder;                           ///< no triangles: points sorted along _lineDir
    Vec2   _lineDir { 1.0, 0.0 };
    Vec2   _center;
    double _epsA = 1e-9;   ///< orientation tolerance (twice a triangle area) [m^2]
    double _b = 0.0;   ///< best-fit plane dz/dx (east)
    double _c = 0.0;   ///< best-fit plane dz/dy (north)
    double _minZ = 0.0;
    double _maxZ = 0.0;
};

/// Adds points on the legs of path so that, flying straight between consecutive points at
/// surface + constant height, the drone stays within tolM of surface + height: first where a leg
/// crosses into a triangle with a different slope, then by halving (maxDepth times at most) where
/// the outside-edge rule still bends the surface. Added points take sprayToNext of the leg they
/// split (the sprayer stays on through a lane).
std::vector<PathPoint> densifyForSurface(const std::vector<PathPoint> &path, const SurfaceModel &surface,
                                         double tolM = 0.25, int maxDepth = 6);

/// densifyForSurface() with a limit on the points it adds: while more than maxAdded points would
/// be added, the tolerance is doubled (up to 5 times). usedTolM gets the tolerance used.
std::vector<PathPoint> densifyForSurfaceBudget(const std::vector<PathPoint> &path, const SurfaceModel &surface,
                                               double tolM, size_t maxAdded, double *usedTolM = nullptr);

/// Samples closer than radiusM to an earlier group are averaged into it (position and height)
std::vector<ElevationSample> mergeCloseSamples(const std::vector<ElevationSample> &samples, double radiusM);

/// Largest height the straight legs of path run BELOW the surface (surface - leg), sampled every
/// stepM [m]; 0 when they never do. Lanes are flown straight from end to end ("Ikuti track"), so
/// this is how far a lane can dip under the surface between points that are not on one plane.
double maxSurfaceAbovePath(const std::vector<PathPoint> &path, const SurfaceModel &surface, double stepM = 1.0);

/// Largest |surface - straight leg| over the legs of path, sampled every stepM [m]
double maxSurfaceDeviation(const std::vector<PathPoint> &path, const SurfaceModel &surface, double stepM = 0.5);

} // namespace agri
