#include "SurfaceModel.h"

#include <algorithm>
#include <cmath>

namespace agri {

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kExactRadiusM = 0.05;   ///< closer than this to a sample: its height exactly
constexpr double kMergeRadiusM = 1.5;    ///< samples closer than this are averaged into one

double dist2(const Vec2 &a, const Vec2 &b)
{
    const double dx = a.x - b.x;
    const double dy = a.y - b.y;
    return dx * dx + dy * dy;
}

} // namespace

std::vector<ElevationSample> mergeCloseSamples(const std::vector<ElevationSample> &samples, double radiusM)
{
    struct Cluster { double sx = 0.0, sy = 0.0, sz = 0.0; int n = 0; };
    std::vector<Cluster> clusters;
    const double r2 = radiusM * radiusM;
    for (const ElevationSample &s : samples) {
        Cluster *hit = nullptr;
        for (Cluster &c : clusters) {
            if (dist2(s.p, Vec2 { c.sx / c.n, c.sy / c.n }) < r2) {
                hit = &c;
                break;
            }
        }
        if (!hit) {
            clusters.push_back({});
            hit = &clusters.back();
        }
        hit->sx += s.p.x;
        hit->sy += s.p.y;
        hit->sz += s.z;
        hit->n++;
    }
    std::vector<ElevationSample> out;
    out.reserve(clusters.size());
    for (const Cluster &c : clusters) {
        out.push_back({ Vec2 { c.sx / c.n, c.sy / c.n }, c.sz / c.n });
    }
    return out;
}

SurfaceModel::SurfaceModel(std::vector<ElevationSample> samples)
    : _samples(mergeCloseSamples(samples, kMergeRadiusM))
{
    if (_samples.empty()) {
        return;
    }
    const double n = static_cast<double>(_samples.size());
    double sumZ = 0.0;
    _minZ = _maxZ = _samples.front().z;
    for (const ElevationSample &s : _samples) {
        _center.x += s.p.x / n;
        _center.y += s.p.y / n;
        sumZ += s.z;
        _minZ = std::min(_minZ, s.z);
        _maxZ = std::max(_maxZ, s.z);
    }
    _a = sumZ / n;

    // Least squares slope with centred coordinates. The small ridge term keeps the slope at zero
    // in a direction the samples do not span (one sample: flat; two: slope along their line).
    double sxx = 0.0, syy = 0.0, sxy = 0.0, sxz = 0.0, syz = 0.0;
    for (const ElevationSample &s : _samples) {
        const double dx = s.p.x - _center.x;
        const double dy = s.p.y - _center.y;
        const double dz = s.z - _a;
        sxx += dx * dx;
        syy += dy * dy;
        sxy += dx * dy;
        sxz += dx * dz;
        syz += dy * dz;
    }
    const double ridge = 1e-12 * (sxx + syy) + 1e-12;
    sxx += ridge;
    syy += ridge;
    const double det = sxx * syy - sxy * sxy;
    if (std::fabs(det) > 1e-12) {
        _b = (sxz * syy - syz * sxy) / det;
        _c = (syz * sxx - sxz * sxy) / det;
    }

    _residual.reserve(_samples.size());
    for (const ElevationSample &s : _samples) {
        _residual.push_back(s.z - _plane(s.p));
    }
}

double SurfaceModel::_plane(const Vec2 &p) const
{
    return _a + _b * (p.x - _center.x) + _c * (p.y - _center.y);
}

double SurfaceModel::at(const Vec2 &p) const
{
    if (_samples.empty()) {
        return 0.0;
    }
    double wSum = 0.0;
    double rSum = 0.0;
    for (size_t i = 0; i < _samples.size(); ++i) {
        const double d2 = dist2(p, _samples[i].p);
        if (d2 < kExactRadiusM * kExactRadiusM) {
            return _samples[i].z;
        }
        const double w = 1.0 / d2;   // inverse distance squared
        wSum += w;
        rSum += w * _residual[i];
    }
    return _plane(p) + ((wSum > 0.0) ? rSum / wSum : 0.0);
}

double SurfaceModel::slopeDeg() const
{
    return std::atan(std::hypot(_b, _c)) * 180.0 / kPi;
}

double SurfaceModel::uphillBearingDeg() const
{
    if (std::hypot(_b, _c) < 1e-9) {
        return 0.0;
    }
    double deg = std::atan2(_b, _c) * 180.0 / kPi;   // east component over north component
    if (deg < 0.0) {
        deg += 360.0;
    }
    return deg;
}

// ---------------------------------------------------------------------------------------------

namespace {

void splitLeg(const Vec2 &a, const Vec2 &b, const SurfaceModel &s, double tol, int depth,
              bool spray, std::vector<PathPoint> &out)
{
    if (depth <= 0) {
        return;
    }
    const double za = s.at(a);
    const double zb = s.at(b);
    double worst = 0.0;
    for (double t : { 0.25, 0.5, 0.75 }) {
        const Vec2 m { a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t };
        worst = std::max(worst, std::fabs(s.at(m) - (za + (zb - za) * t)));
    }
    if (worst <= tol) {
        return;
    }
    const Vec2 mid { (a.x + b.x) / 2.0, (a.y + b.y) / 2.0 };
    splitLeg(a, mid, s, tol, depth - 1, spray, out);
    out.push_back({ mid, spray });
    splitLeg(mid, b, s, tol, depth - 1, spray, out);
}

} // namespace

std::vector<PathPoint> densifyForSurface(const std::vector<PathPoint> &path, const SurfaceModel &surface,
                                         double tolM, int maxDepth)
{
    if (!surface.valid() || path.size() < 2) {
        return path;
    }
    std::vector<PathPoint> out;
    out.reserve(path.size() * 2);
    for (size_t i = 0; i + 1 < path.size(); ++i) {
        out.push_back(path[i]);
        splitLeg(path[i].p, path[i + 1].p, surface, tolM, maxDepth, path[i].sprayToNext, out);
    }
    out.push_back(path.back());
    return out;
}

std::vector<PathPoint> densifyForSurfaceBudget(const std::vector<PathPoint> &path, const SurfaceModel &surface,
                                               double tolM, size_t maxAdded, double *usedTolM)
{
    double tol = tolM;
    std::vector<PathPoint> out = densifyForSurface(path, surface, tol);
    for (int i = 0; (i < 5) && (out.size() > path.size() + maxAdded); ++i) {
        tol *= 2.0;
        out = densifyForSurface(path, surface, tol);
    }
    if (usedTolM) {
        *usedTolM = tol;
    }
    return out;
}

double maxSurfaceDeviation(const std::vector<PathPoint> &path, const SurfaceModel &surface, double stepM)
{
    double worst = 0.0;
    for (size_t i = 0; i + 1 < path.size(); ++i) {
        const Vec2 &a = path[i].p;
        const Vec2 &b = path[i + 1].p;
        const double len = std::sqrt(dist2(a, b));
        const int steps = std::max(1, static_cast<int>(std::ceil(len / stepM)));
        const double za = surface.at(a);
        const double zb = surface.at(b);
        for (int k = 1; k < steps; ++k) {
            const double t = static_cast<double>(k) / steps;
            const Vec2 m { a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t };
            worst = std::max(worst, std::fabs(surface.at(m) - (za + (zb - za) * t)));
        }
    }
    return worst;
}

} // namespace agri
