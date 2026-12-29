#include "SurfaceModel.h"

#include <algorithm>
#include <cmath>
#include <functional>

namespace agri {

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kMergeRadiusM = 1.5;    ///< points closer than this are averaged into one

double dist2(const Vec2 &a, const Vec2 &b)
{
    const double dx = a.x - b.x;
    const double dy = a.y - b.y;
    return dx * dx + dy * dy;
}

Vec2 sub(const Vec2 &a, const Vec2 &b) { return { a.x - b.x, a.y - b.y }; }
double dot(const Vec2 &a, const Vec2 &b) { return a.x * b.x + a.y * b.y; }
double cross2(const Vec2 &a, const Vec2 &b) { return a.x * b.y - a.y * b.x; }

/// > 0: c left of o -> a (twice the signed area of o, a, c)
double orient(const Vec2 &o, const Vec2 &a, const Vec2 &c)
{
    return (a.x - o.x) * (c.y - o.y) - (a.y - o.y) * (c.x - o.x);
}

/// > 0: d inside the circumcircle of the counter-clockwise triangle a, b, c
double inCircle(const Vec2 &a, const Vec2 &b, const Vec2 &c, const Vec2 &d)
{
    const double adx = a.x - d.x, ady = a.y - d.y;
    const double bdx = b.x - d.x, bdy = b.y - d.y;
    const double cdx = c.x - d.x, cdy = c.y - d.y;
    return (adx * adx + ady * ady) * (bdx * cdy - cdx * bdy)
         - (bdx * bdx + bdy * bdy) * (adx * cdy - cdx * ady)
         + (cdx * cdx + cdy * cdy) * (adx * bdy - bdx * ady);
}

/// Convex hull, counter-clockwise, points on its edges left out (monotone chain)
std::vector<int> convexHull(const std::vector<Vec2> &p, double eps)
{
    std::vector<int> idx(p.size());
    for (size_t i = 0; i < p.size(); ++i) {
        idx[i] = static_cast<int>(i);
    }
    std::sort(idx.begin(), idx.end(), [&p](int a, int b) {
        return (p[a].x < p[b].x) || ((p[a].x == p[b].x) && (p[a].y < p[b].y));
    });
    std::vector<int> h(2 * idx.size());
    size_t k = 0;
    for (int i : idx) {
        while (k >= 2 && orient(p[h[k - 2]], p[h[k - 1]], p[i]) <= eps) {
            --k;
        }
        h[k++] = i;
    }
    for (size_t j = idx.size() - 1, t = k + 1; j-- > 0;) {
        const int i = idx[j];
        while (k >= t && orient(p[h[k - 2]], p[h[k - 1]], p[i]) <= eps) {
            --k;
        }
        h[k++] = i;
    }
    h.resize(k > 0 ? k - 1 : 0);
    return h;
}

/// Third vertex of the triangle that has the directed edge u -> v, -1 = none; tri gets its index
int opposite(const std::vector<std::array<int, 3>> &tris, int u, int v, size_t *tri)
{
    for (size_t t = 0; t < tris.size(); ++t) {
        for (int e = 0; e < 3; ++e) {
            if (tris[t][e] == u && tris[t][(e + 1) % 3] == v) {
                if (tri) {
                    *tri = t;
                }
                return tris[t][(e + 2) % 3];
            }
        }
    }
    return -1;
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
    double meanZ = 0.0;
    _minZ = _maxZ = _samples.front().z;
    for (const ElevationSample &s : _samples) {
        _center.x += s.p.x / n;
        _center.y += s.p.y / n;
        meanZ += s.z / n;
        _minZ = std::min(_minZ, s.z);
        _maxZ = std::max(_maxZ, s.z);
    }

    // Best-fit plane, only for the overall slope shown in the editor. The small ridge term keeps
    // the slope at zero in a direction the points do not span.
    double sxx = 0.0, syy = 0.0, sxy = 0.0, sxz = 0.0, syz = 0.0;
    for (const ElevationSample &s : _samples) {
        const double dx = s.p.x - _center.x;
        const double dy = s.p.y - _center.y;
        const double dz = s.z - meanZ;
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

    _pts.reserve(_samples.size());
    for (const ElevationSample &s : _samples) {
        _pts.push_back(sub(s.p, _center));
    }
    _triangulate();
}

void SurfaceModel::_triangulate()
{
    const size_t n = _pts.size();
    double ext = 1.0;
    for (const Vec2 &p : _pts) {
        ext = std::max({ ext, std::fabs(p.x), std::fabs(p.y) });
    }
    _epsA = 1e-9 * ext * ext;
    const double epsC = 1e-9 * ext * ext * ext * ext;

    // direction of the line through the two points farthest apart (points on one line)
    int f0 = 0, f1 = 0;
    double best = 0.0;
    for (size_t i = 0; i < n; ++i) {
        for (size_t j = i + 1; j < n; ++j) {
            const double d = dist2(_pts[i], _pts[j]);
            if (d > best) {
                best = d;
                f0 = static_cast<int>(i);
                f1 = static_cast<int>(j);
            }
        }
    }
    if (best > 0.0) {
        const double len = std::sqrt(best);
        _lineDir = { (_pts[f1].x - _pts[f0].x) / len, (_pts[f1].y - _pts[f0].y) / len };
    }

    const std::vector<int> hull = (n >= 3) ? convexHull(_pts, _epsA) : std::vector<int>();
    if (hull.size() < 3) {
        for (size_t i = 0; i < n; ++i) {
            _lineOrder.push_back(static_cast<int>(i));
        }
        std::sort(_lineOrder.begin(), _lineOrder.end(), [this](int a, int b) {
            return dot(_pts[a], _lineDir) < dot(_pts[b], _lineDir);
        });
        return;
    }

    // fan over the hull, then every other point split into the triangle it falls in
    for (size_t i = 1; i + 1 < hull.size(); ++i) {
        _tris.push_back({ hull[0], hull[i], hull[i + 1] });
    }
    std::vector<char> onHull(n, 0);
    for (int h : hull) {
        onHull[h] = 1;
    }
    for (size_t pi = 0; pi < n; ++pi) {
        if (onHull[pi]) {
            continue;
        }
        const int i = static_cast<int>(pi);
        const Vec2 &q = _pts[pi];
        for (size_t t = 0; t < _tris.size(); ++t) {
            const std::array<int, 3> tri = _tris[t];
            const double o[3] = { orient(_pts[tri[0]], _pts[tri[1]], q), orient(_pts[tri[1]], _pts[tri[2]], q),
                                  orient(_pts[tri[2]], _pts[tri[0]], q) };
            if (o[0] < -_epsA || o[1] < -_epsA || o[2] < -_epsA) {
                continue;
            }
            int edge = -1;
            for (int e = 0; e < 3; ++e) {
                if (o[e] <= _epsA) {
                    edge = e;
                    break;
                }
            }
            if (edge < 0) {
                _tris[t] = { tri[0], tri[1], i };
                _tris.push_back({ tri[1], tri[2], i });
                _tris.push_back({ tri[2], tri[0], i });
            } else {
                // on the edge u -> v: split this triangle and the one on the other side
                const int u = tri[edge];
                const int v = tri[(edge + 1) % 3];
                const int w = tri[(edge + 2) % 3];
                _tris[t] = { u, i, w };
                _tris.push_back({ i, v, w });
                size_t t2 = 0;
                const int w2 = opposite(_tris, v, u, &t2);
                if (w2 >= 0) {
                    _tris[t2] = { v, i, w2 };
                    _tris.push_back({ i, u, w2 });
                }
            }
            break;
        }
    }

    // Lawson flips to the Delaunay triangulation (no point inside another triangle's circle):
    // thin triangles are avoided, so the surface between the points stays as even as possible
    const size_t maxFlips = 50 + 10 * n * n;
    size_t flips = 0;
    bool flipped = true;
    while (flipped && flips < maxFlips) {
        flipped = false;
        for (size_t t = 0; t < _tris.size() && !flipped; ++t) {
            for (int e = 0; e < 3 && !flipped; ++e) {
                const int u = _tris[t][e];
                const int v = _tris[t][(e + 1) % 3];
                const int a = _tris[t][(e + 2) % 3];
                size_t t2 = 0;
                const int b = opposite(_tris, v, u, &t2);
                if (b < 0 || inCircle(_pts[u], _pts[v], _pts[a], _pts[b]) <= epsC) {
                    continue;
                }
                if (orient(_pts[a], _pts[b], _pts[u]) * orient(_pts[a], _pts[b], _pts[v]) >= 0.0) {
                    continue;   // quad not convex: the other diagonal would leave it
                }
                std::array<int, 3> n1 { a, u, b };
                std::array<int, 3> n2 { b, v, a };
                if (orient(_pts[n1[0]], _pts[n1[1]], _pts[n1[2]]) < 0.0) {
                    std::swap(n1[1], n1[2]);
                }
                if (orient(_pts[n2[0]], _pts[n2[1]], _pts[n2[2]]) < 0.0) {
                    std::swap(n2[1], n2[2]);
                }
                _tris[t] = n1;
                _tris[t2] = n2;
                flipped = true;
                ++flips;
            }
        }
    }

    for (const std::array<int, 3> &tri : _tris) {
        const Vec2 &pa = _pts[tri[0]];
        const Vec2 &pb = _pts[tri[1]];
        const Vec2 &pc = _pts[tri[2]];
        const double za = _samples[tri[0]].z;
        const double zb = _samples[tri[1]].z;
        const double zc = _samples[tri[2]].z;
        const double d = orient(pa, pb, pc);
        double c1 = 0.0;
        double c2 = 0.0;
        if (std::fabs(d) > 1e-12) {
            c1 = ((zb - za) * (pc.y - pa.y) - (pb.y - pa.y) * (zc - za)) / d;
            c2 = ((pb.x - pa.x) * (zc - za) - (zb - za) * (pc.x - pa.x)) / d;
        }
        _triPlane.push_back({ za - c1 * pa.x - c2 * pa.y, c1, c2 });
        for (int e = 0; e < 3; ++e) {
            const int u = tri[e];
            const int v = tri[(e + 1) % 3];
            if (opposite(_tris, v, u, nullptr) < 0) {
                _outerEdges.push_back({ u, v });
                _edges.push_back({ u, v });
            } else if (u < v) {
                _edges.push_back({ u, v });
            }
        }
    }
}

double SurfaceModel::_planeAt(int tri, const Vec2 &q) const
{
    const std::array<double, 3> &c = _triPlane[tri];
    return c[0] + c[1] * q.x + c[2] * q.y;
}

double SurfaceModel::_outsideAt(const Vec2 &q) const
{
    double bestD = -1.0;
    double zEdge = 0.0;
    int    tri   = -1;
    for (const std::array<int, 2> &e : _outerEdges) {
        const Vec2 &u = _pts[e[0]];
        const Vec2 &v = _pts[e[1]];
        const Vec2 uv = sub(v, u);
        const double l2 = dot(uv, uv);
        const double t = (l2 > 0.0) ? std::clamp(dot(sub(q, u), uv) / l2, 0.0, 1.0) : 0.0;
        const Vec2 m { u.x + uv.x * t, u.y + uv.y * t };
        const double d = dist2(q, m);
        if (bestD < 0.0 || d < bestD) {
            bestD = d;
            zEdge = _samples[e[0]].z + (_samples[e[1]].z - _samples[e[0]].z) * t;
            size_t ti = 0;
            opposite(_tris, e[0], e[1], &ti);
            tri = static_cast<int>(ti);
        }
    }
    return (tri >= 0) ? std::max(zEdge, _planeAt(tri, q)) : zEdge;
}

double SurfaceModel::_lineAt(const Vec2 &q) const
{
    const size_t m = _lineOrder.size();
    std::vector<double> s(m);
    for (size_t k = 0; k < m; ++k) {
        s[k] = dot(_pts[_lineOrder[k]], _lineDir);
    }
    const double sq = dot(q, _lineDir);
    auto zOf = [this](size_t k) { return _samples[_lineOrder[k]].z; };
    if (m == 1) {
        return zOf(0);
    }
    auto lerp = [&](size_t k0, size_t k1) {
        const double ds = s[k1] - s[k0];
        return (std::fabs(ds) < 1e-9) ? zOf(k1) : zOf(k0) + (zOf(k1) - zOf(k0)) * (sq - s[k0]) / ds;
    };
    if (sq <= s[0]) {
        return std::max(zOf(0), lerp(0, 1));            // past the first point: never below it
    }
    if (sq >= s[m - 1]) {
        return std::max(zOf(m - 1), lerp(m - 2, m - 1));
    }
    size_t k = 0;
    while (k + 2 < m && sq > s[k + 1]) {
        ++k;
    }
    return lerp(k, k + 1);
}

double SurfaceModel::at(const Vec2 &p) const
{
    if (_samples.empty()) {
        return 0.0;
    }
    const Vec2 q = sub(p, _center);
    if (_tris.empty()) {
        return _lineAt(q);
    }
    for (size_t t = 0; t < _tris.size(); ++t) {
        const std::array<int, 3> &tri = _tris[t];
        if (orient(_pts[tri[0]], _pts[tri[1]], q) >= -_epsA && orient(_pts[tri[1]], _pts[tri[2]], q) >= -_epsA
                && orient(_pts[tri[2]], _pts[tri[0]], q) >= -_epsA) {
            return _planeAt(static_cast<int>(t), q);
        }
    }
    return _outsideAt(q);
}

std::vector<double> SurfaceModel::breaks(const Vec2 &a, const Vec2 &b) const
{
    std::vector<double> ts;
    if (_samples.size() < 2) {
        return ts;
    }
    const Vec2 A = sub(a, _center);
    const Vec2 r = sub(b, a);
    if (dot(r, r) < 1e-12) {
        return ts;
    }
    if (!_tris.empty()) {
        for (const std::array<int, 2> &e : _edges) {
            const Vec2 &u = _pts[e[0]];
            const Vec2 sv = sub(_pts[e[1]], u);
            const double denom = cross2(r, sv);
            if (std::fabs(denom) < 1e-12 * std::sqrt(dot(r, r) * dot(sv, sv))) {
                continue;   // parallel
            }
            const Vec2 au = sub(u, A);
            const double t = cross2(au, sv) / denom;
            const double w = cross2(au, r) / denom;
            if (t > 1e-9 && t < 1.0 - 1e-9 && w >= -1e-9 && w <= 1.0 + 1e-9) {
                ts.push_back(t);
            }
        }
    } else {
        const double sa = dot(A, _lineDir);
        const double sb = dot(sub(b, _center), _lineDir);
        if (std::fabs(sb - sa) > 1e-9) {
            for (int k : _lineOrder) {
                const double t = (dot(_pts[k], _lineDir) - sa) / (sb - sa);
                if (t > 1e-9 && t < 1.0 - 1e-9) {
                    ts.push_back(t);
                }
            }
        }
    }
    std::sort(ts.begin(), ts.end());
    ts.erase(std::unique(ts.begin(), ts.end(), [](double x, double y) { return std::fabs(x - y) < 1e-9; }), ts.end());
    return ts;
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

Vec2 lerpPoint(const Vec2 &a, const Vec2 &b, double t)
{
    return { a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t };
}

/// Halving where the surface still bends inside a leg (outside the triangles)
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
        worst = std::max(worst, std::fabs(s.at(lerpPoint(a, b, t)) - (za + (zb - za) * t)));
    }
    if (worst <= tol) {
        return;
    }
    const Vec2 mid = lerpPoint(a, b, 0.5);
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
        const Vec2 &a = path[i].p;
        const Vec2 &b = path[i + 1].p;
        const bool spray = path[i].sprayToNext;
        out.push_back(path[i]);

        // Profile of the surface along the leg: linear between the breaks. Keep the breaks the
        // straight 3D line would miss by more than tolM (Douglas-Peucker on the profile).
        std::vector<double> t { 0.0 };
        for (double x : surface.breaks(a, b)) {
            t.push_back(x);
        }
        t.push_back(1.0);
        std::vector<double> z(t.size());
        for (size_t k = 0; k < t.size(); ++k) {
            z[k] = surface.at(lerpPoint(a, b, t[k]));
        }
        std::vector<char> keep(t.size(), 0);
        keep.front() = keep.back() = 1;
        std::function<void(size_t, size_t)> simplify = [&](size_t i0, size_t i1) {
            size_t worstK = 0;
            double worst = tolM;
            for (size_t k = i0 + 1; k < i1; ++k) {
                const double f = (t[k] - t[i0]) / (t[i1] - t[i0]);
                const double d = std::fabs(z[k] - (z[i0] + (z[i1] - z[i0]) * f));
                if (d > worst) {
                    worst = d;
                    worstK = k;
                }
            }
            if (worstK > 0) {
                keep[worstK] = 1;
                simplify(i0, worstK);
                simplify(worstK, i1);
            }
        };
        simplify(0, t.size() - 1);

        double t0 = 0.0;
        for (size_t k = 1; k < t.size(); ++k) {
            if (!keep[k]) {
                continue;
            }
            const Vec2 p0 = lerpPoint(a, b, t0);
            const Vec2 p1 = lerpPoint(a, b, t[k]);
            splitLeg(p0, p1, surface, tolM, maxDepth, spray, out);
            if (k + 1 < t.size()) {
                out.push_back({ p1, spray });
            }
            t0 = t[k];
        }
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

double maxSurfaceAbovePath(const std::vector<PathPoint> &path, const SurfaceModel &surface, double stepM)
{
    double worst = 0.0;
    if (!surface.valid()) {
        return worst;
    }
    for (size_t i = 0; i + 1 < path.size(); ++i) {
        const Vec2 &a = path[i].p;
        const Vec2 &b = path[i + 1].p;
        const double len = std::sqrt(dist2(a, b));
        const int steps = std::max(1, static_cast<int>(std::ceil(len / stepM)));
        const double za = surface.at(a);
        const double zb = surface.at(b);
        for (int k = 1; k < steps; ++k) {
            const double t = static_cast<double>(k) / steps;
            worst = std::max(worst, surface.at(lerpPoint(a, b, t)) - (za + (zb - za) * t));
        }
    }
    return worst;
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
            worst = std::max(worst, std::fabs(surface.at(lerpPoint(a, b, t)) - (za + (zb - za) * t)));
        }
    }
    return worst;
}

} // namespace agri
