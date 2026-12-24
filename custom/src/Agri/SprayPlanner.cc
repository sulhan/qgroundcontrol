#include "SprayPlanner.h"

#include <algorithm>
#include <cmath>
#include <functional>
#include <limits>
#include <queue>

namespace agri {

namespace {

constexpr double kPi        = 3.14159265358979323846;
constexpr double kEps       = 1e-9;
constexpr int    kMaxLanes  = 4000;   // guards the UI against absurd swath/field combinations
constexpr double kTransitClearance = 0.5;   // extra metres between transit routes and obstacle keep-out

struct Interval {
    double a;
    double b;
};
using IntervalSet = std::vector<Interval>;   // sorted, disjoint

// ---------------------------------------------------------------------------
// Vector helpers
// ---------------------------------------------------------------------------

Vec2 operator+(const Vec2 &a, const Vec2 &b) { return {a.x + b.x, a.y + b.y}; }
Vec2 operator-(const Vec2 &a, const Vec2 &b) { return {a.x - b.x, a.y - b.y}; }
Vec2 operator*(const Vec2 &a, double s)      { return {a.x * s, a.y * s}; }
double dot(const Vec2 &a, const Vec2 &b)     { return a.x * b.x + a.y * b.y; }
double cross(const Vec2 &a, const Vec2 &b)   { return a.x * b.y - a.y * b.x; }
double norm(const Vec2 &a)                   { return std::sqrt(dot(a, a)); }
double dist(const Vec2 &a, const Vec2 &b)    { return norm(a - b); }

/// Rotates the world so that a lane with compass bearing theta points along +y.
struct Frame {
    double c = 1.0;
    double s = 0.0;

    explicit Frame(double bearingDeg)
    {
        const double t = bearingDeg * kPi / 180.0;
        c = std::cos(t);
        s = std::sin(t);
    }
    Vec2 toLane(const Vec2 &v) const   { return {v.x * c - v.y * s, v.x * s + v.y * c}; }
    Vec2 fromLane(const Vec2 &v) const { return {v.x * c + v.y * s, -v.x * s + v.y * c}; }
    Ring toLane(const Ring &r) const
    {
        Ring out;
        out.reserve(r.size());
        for (const Vec2 &v : r) {
            out.push_back(toLane(v));
        }
        return out;
    }
};

double signedArea(const Ring &r)
{
    double a = 0.0;
    const size_t n = r.size();
    for (size_t i = 0; i < n; ++i) {
        const Vec2 &p = r[i];
        const Vec2 &q = r[(i + 1) % n];
        a += cross(p, q);
    }
    return 0.5 * a;
}

bool segmentsProperlyIntersect(const Vec2 &p1, const Vec2 &p2, const Vec2 &q1, const Vec2 &q2)
{
    const double d1 = cross(p2 - p1, q1 - p1);
    const double d2 = cross(p2 - p1, q2 - p1);
    const double d3 = cross(q2 - q1, p1 - q1);
    const double d4 = cross(q2 - q1, p2 - q1);
    return (((d1 > kEps) && (d2 < -kEps)) || ((d1 < -kEps) && (d2 > kEps)))
        && (((d3 > kEps) && (d4 < -kEps)) || ((d3 < -kEps) && (d4 > kEps)));
}

Ring removeDuplicateVertices(const Ring &r)
{
    Ring out;
    for (const Vec2 &v : r) {
        if (out.empty() || dist(out.back(), v) > 1e-6) {
            out.push_back(v);
        }
    }
    while (out.size() > 1 && dist(out.front(), out.back()) <= 1e-6) {
        out.pop_back();
    }
    return out;
}

Ring convexHull(Ring pts)
{
    std::sort(pts.begin(), pts.end(), [](const Vec2 &a, const Vec2 &b) {
        return (a.x < b.x) || ((a.x == b.x) && (a.y < b.y));
    });
    if (pts.size() < 3) {
        return pts;
    }
    Ring hull(2 * pts.size());
    size_t k = 0;
    for (size_t i = 0; i < pts.size(); ++i) {
        while ((k >= 2) && (cross(hull[k - 1] - hull[k - 2], pts[i] - hull[k - 2]) <= 0)) {
            --k;
        }
        hull[k++] = pts[i];
    }
    for (size_t i = pts.size() - 1, t = k + 1; i > 0; --i) {
        while ((k >= t) && (cross(hull[k - 1] - hull[k - 2], pts[i - 1] - hull[k - 2]) <= 0)) {
            --k;
        }
        hull[k++] = pts[i - 1];
    }
    hull.resize(k - 1);
    return hull;   // counter-clockwise
}

// ---------------------------------------------------------------------------
// Interval arithmetic along a vertical lane line x = const
// ---------------------------------------------------------------------------

IntervalSet normalise(IntervalSet s)
{
    std::sort(s.begin(), s.end(), [](const Interval &l, const Interval &r) { return l.a < r.a; });
    IntervalSet out;
    for (const Interval &iv : s) {
        if (iv.b <= iv.a) {
            continue;
        }
        if (!out.empty() && (iv.a <= out.back().b)) {
            out.back().b = std::max(out.back().b, iv.b);
        } else {
            out.push_back(iv);
        }
    }
    return out;
}

IntervalSet subtract(const IntervalSet &from, const IntervalSet &cut)
{
    IntervalSet out;
    for (const Interval &f : from) {
        double start = f.a;
        for (const Interval &c : cut) {
            if (c.b <= start) {
                continue;
            }
            if (c.a >= f.b) {
                break;
            }
            if (c.a > start) {
                out.push_back({start, c.a});
            }
            start = std::max(start, c.b);
            if (start >= f.b) {
                break;
            }
        }
        if (start < f.b) {
            out.push_back({start, f.b});
        }
    }
    return out;
}

/// Even-odd intersection of the line x = lx with a polygon.
IntervalSet lineThroughPolygon(const Ring &r, double lx)
{
    std::vector<double> ys;
    const size_t n = r.size();
    for (size_t i = 0; i < n; ++i) {
        const Vec2 &p = r[i];
        const Vec2 &q = r[(i + 1) % n];
        if (((p.x <= lx) && (q.x > lx)) || ((q.x <= lx) && (p.x > lx))) {
            ys.push_back(p.y + (lx - p.x) * (q.y - p.y) / (q.x - p.x));
        }
    }
    std::sort(ys.begin(), ys.end());
    IntervalSet out;
    for (size_t i = 0; i + 1 < ys.size(); i += 2) {
        out.push_back({ys[i], ys[i + 1]});
    }
    return out;
}

void appendDisc(IntervalSet &s, const Vec2 &c, double r, double lx)
{
    const double dx = lx - c.x;
    if (std::fabs(dx) < r) {
        const double h = std::sqrt(r * r - dx * dx);
        s.push_back({c.y - h, c.y + h});
    }
}

/// Intersection of x = lx with the capsule (segment p-q swept by a disc of radius r).
void appendCapsule(IntervalSet &s, const Vec2 &p, const Vec2 &q, double r, double lx)
{
    if (r <= 0.0) {
        return;
    }
    appendDisc(s, p, r, lx);
    appendDisc(s, q, r, lx);
    const Vec2 d = q - p;
    const double len = norm(d);
    if (len < 1e-9) {
        return;
    }
    const Vec2 nrm{-d.y / len * r, d.x / len * r};
    const Ring rect{p + nrm, q + nrm, q - nrm, p - nrm};
    for (const Interval &iv : lineThroughPolygon(rect, lx)) {
        s.push_back(iv);
    }
}

void appendRingBand(IntervalSet &s, const Ring &r, double margin, double lx)
{
    const size_t n = r.size();
    for (size_t i = 0; i < n; ++i) {
        appendCapsule(s, r[i], r[(i + 1) % n], margin, lx);
    }
}

// ---------------------------------------------------------------------------
// Obstacle-aware transit routing
// ---------------------------------------------------------------------------

double distPointSegment(const Vec2 &p, const Vec2 &a, const Vec2 &b)
{
    const Vec2 d = b - a;
    const double l2 = dot(d, d);
    double t = (l2 > 0.0) ? dot(p - a, d) / l2 : 0.0;
    t = std::max(0.0, std::min(1.0, t));
    return dist(p, a + d * t);
}

double distSegmentSegment(const Vec2 &a1, const Vec2 &a2, const Vec2 &b1, const Vec2 &b2)
{
    if (segmentsProperlyIntersect(a1, a2, b1, b2)) {
        return 0.0;
    }
    return std::min(std::min(distPointSegment(a1, b1, b2), distPointSegment(a2, b1, b2)),
                    std::min(distPointSegment(b1, a1, a2), distPointSegment(b2, a1, a2)));
}

bool insideConvex(const Ring &h, const Vec2 &p)
{
    const size_t n = h.size();
    for (size_t i = 0; i < n; ++i) {
        if (cross(h[(i + 1) % n] - h[i], p - h[i]) < 0.0) {
            return false;
        }
    }
    return true;
}

/// Distance from segment a-b to a convex CCW polygon treated as a solid region.
double distSegmentConvex(const Vec2 &a, const Vec2 &b, const Ring &h)
{
    if (insideConvex(h, a) || insideConvex(h, b)) {
        return 0.0;
    }
    double d = std::numeric_limits<double>::infinity();
    const size_t n = h.size();
    for (size_t i = 0; i < n; ++i) {
        d = std::min(d, distSegmentSegment(a, b, h[i], h[(i + 1) % n]));
    }
    return d;
}

struct Router {
    std::vector<Ring> keepOut;    // obstacle hulls (convex, CCW) in the lane frame
    std::vector<Ring> inflated;   // hulls inflated by margin + clearance: routing nodes
    double margin = 0.0;

    Router(const std::vector<Ring> &obstacleHulls, double keepOutMargin)
        : keepOut(obstacleHulls)
        , margin(keepOutMargin)
    {
        // A circumscribed 16-gon per hull vertex guarantees the inflated hull contains
        // the Minkowski sum hull (+) disc(r), so its vertices and edges keep >= r.
        constexpr int kSides = 16;
        const double r = keepOutMargin + kTransitClearance;
        const double R = r / std::cos(kPi / kSides);
        for (const Ring &hull : keepOut) {
            Ring pts;
            for (const Vec2 &v : hull) {
                for (int k = 0; k < kSides; ++k) {
                    const double a = (2.0 * kPi * k) / kSides;
                    pts.push_back({v.x + R * std::cos(a), v.y + R * std::sin(a)});
                }
            }
            inflated.push_back(convexHull(pts));
        }
    }

    /// true: segment a-b keeps at least `margin` from every obstacle hull.
    bool visible(const Vec2 &a, const Vec2 &b) const
    {
        for (const Ring &h : keepOut) {
            if (distSegmentConvex(a, b, h) < margin - 1e-6) {
                return false;
            }
        }
        return true;
    }

    /// Shortest obstacle-free polyline from a to b (inclusive). Returns {a, b} if
    /// the direct leg is clear. Sets fallback when no route exists.
    std::vector<Vec2> route(const Vec2 &a, const Vec2 &b, bool &fallback) const
    {
        if (keepOut.empty() || visible(a, b)) {
            return {a, b};
        }
        std::vector<Vec2> nodes{a, b};
        for (const Ring &h : inflated) {
            nodes.insert(nodes.end(), h.begin(), h.end());
        }
        const size_t n = nodes.size();
        std::vector<double> best(n, std::numeric_limits<double>::infinity());
        std::vector<int> prev(n, -1);
        using QItem = std::pair<double, size_t>;
        std::priority_queue<QItem, std::vector<QItem>, std::greater<QItem>> pq;
        best[0] = 0.0;
        pq.push({0.0, 0});
        while (!pq.empty()) {
            const auto [cost, u] = pq.top();
            pq.pop();
            if (cost > best[u]) {
                continue;
            }
            if (u == 1) {
                break;
            }
            for (size_t v = 0; v < n; ++v) {
                if (v == u) {
                    continue;
                }
                const double c = cost + dist(nodes[u], nodes[v]);
                if ((c < best[v]) && visible(nodes[u], nodes[v])) {
                    best[v] = c;
                    prev[v] = static_cast<int>(u);
                    pq.push({c, v});
                }
            }
        }
        if (prev[1] < 0) {
            fallback = true;
            return {a, b};
        }
        std::vector<Vec2> out;
        for (int v = 1; v >= 0; v = prev[v]) {
            out.push_back(nodes[v]);
            if (v == 0) {
                break;
            }
        }
        std::reverse(out.begin(), out.end());
        return out;
    }
};

// ---------------------------------------------------------------------------
// Boustrophedon cells
// ---------------------------------------------------------------------------

struct Segment {
    int    lane;
    double x;
    double y0;
    double y1;
    int    cell = -1;
};

struct Cell {
    std::vector<int> segs;   // one segment per consecutive lane, ascending lane index
};

bool overlaps(const Segment &a, const Segment &b)
{
    return (std::min(a.y1, b.y1) - std::max(a.y0, b.y0)) > 1e-6;
}

std::vector<Cell> buildCells(std::vector<Segment> &segs, const std::vector<std::vector<int>> &byLane)
{
    std::vector<Cell> cells;
    for (size_t lane = 0; lane < byLane.size(); ++lane) {
        for (int si : byLane[lane]) {
            Segment &s = segs[si];
            int joinCell = -1;
            if (lane > 0) {
                std::vector<int> prevOverlap;
                for (int pi : byLane[lane - 1]) {
                    if (overlaps(segs[pi], s)) {
                        prevOverlap.push_back(pi);
                    }
                }
                if (prevOverlap.size() == 1) {
                    const Segment &p = segs[prevOverlap.front()];
                    int nextOverlapCount = 0;
                    for (int ci : byLane[lane]) {
                        if (overlaps(p, segs[ci])) {
                            ++nextOverlapCount;
                        }
                    }
                    // Only continue a cell whose last segment is in the previous lane
                    if ((nextOverlapCount == 1) && (cells[p.cell].segs.back() == prevOverlap.front())) {
                        joinCell = p.cell;
                    }
                }
            }
            if (joinCell < 0) {
                joinCell = static_cast<int>(cells.size());
                cells.push_back({});
            }
            s.cell = joinCell;
            cells[joinCell].segs.push_back(si);
        }
    }
    return cells;
}

struct Sweep {
    std::vector<std::pair<Vec2, Vec2>> legs;   // spray legs in order (lane frame)
};

/// Snake sweep of a cell starting at the given end lane and y end.
Sweep sweepCell(const Cell &cell, const std::vector<Segment> &segs, bool fromLastLane, bool startAtTop)
{
    Sweep sw;
    std::vector<int> order = cell.segs;
    if (fromLastLane) {
        std::reverse(order.begin(), order.end());
    }
    bool up = !startAtTop;
    Vec2 last;
    for (size_t i = 0; i < order.size(); ++i) {
        const Segment &s = segs[order[i]];
        const Vec2 bottom{s.x, s.y0};
        const Vec2 top{s.x, s.y1};
        if (i > 0) {
            up = dist(last, bottom) <= dist(last, top);
        }
        const Vec2 a = up ? bottom : top;
        const Vec2 b = up ? top : bottom;
        sw.legs.push_back({a, b});
        last = b;
    }
    return sw;
}

} // namespace

// ---------------------------------------------------------------------------
// Public API
// ---------------------------------------------------------------------------

double polygonArea(const Ring &ring)
{
    return std::fabs(signedArea(ring));
}

bool isSimplePolygon(const Ring &ring)
{
    const size_t n = ring.size();
    if (n < 3) {
        return false;
    }
    for (size_t i = 0; i < n; ++i) {
        const Vec2 &a1 = ring[i];
        const Vec2 &a2 = ring[(i + 1) % n];
        for (size_t j = i + 1; j < n; ++j) {
            if ((j == i) || ((j + 1) % n == i) || ((i + 1) % n == j)) {
                continue;
            }
            if (segmentsProperlyIntersect(a1, a2, ring[j], ring[(j + 1) % n])) {
                return false;
            }
        }
    }
    return true;
}

double bestLaneBearing(const Ring &field)
{
    const Ring hull = convexHull(removeDuplicateVertices(field));
    if (hull.size() < 2) {
        return 0.0;
    }
    double bestWidth = std::numeric_limits<double>::infinity();
    double bestBearing = 0.0;
    for (size_t i = 0; i < hull.size(); ++i) {
        const Vec2 e = hull[(i + 1) % hull.size()] - hull[i];
        const double len = norm(e);
        if (len < 1e-6) {
            continue;
        }
        const Vec2 nrm{-e.y / len, e.x / len};
        double lo = std::numeric_limits<double>::infinity();
        double hi = -lo;
        for (const Vec2 &v : hull) {
            const double d = dot(v, nrm);
            lo = std::min(lo, d);
            hi = std::max(hi, d);
        }
        if ((hi - lo) < bestWidth - 1e-6) {
            bestWidth = hi - lo;
            double b = std::atan2(e.x, e.y) * 180.0 / kPi;   // compass bearing of the edge
            b = std::fmod(b + 360.0, 180.0);
            bestBearing = b;
        }
    }
    return bestBearing;
}

std::string planErrorText(PlanError error)
{
    switch (error) {
    case PlanError::None:          return {};
    case PlanError::FieldInvalid:  return "Poligon lahan tidak valid (minimal 3 titik, tidak boleh bersilangan).";
    case PlanError::ParamsInvalid: return "Parameter semprot tidak valid (cek lebar semprot, kecepatan, tangki, margin).";
    case PlanError::NoCoverage:    return "Tidak ada area yang bisa disemprot setelah margin dan zona larangan.";
    }
    return {};
}

SprayPlan planSpray(const Ring &fieldIn, const std::vector<Ring> &obstaclesIn, const SprayParams &prm)
{
    SprayPlan plan;

    const Ring field = removeDuplicateVertices(fieldIn);
    if ((field.size() < 3) || (polygonArea(field) < 1.0) || !isSimplePolygon(field)) {
        plan.error = PlanError::FieldInvalid;
        return plan;
    }
    if (!(prm.swathWidth > 0.1) || !(prm.speed > 0.0) || !(prm.transitSpeed > 0.0) || !(prm.tankLiters > 0.0)
        || (prm.edgeMargin < 0.0) || (prm.obstacleMargin < 0.0) || (prm.doseLPerHa < 0.0) || (prm.minSegment < 0.0)) {
        plan.error = PlanError::ParamsInvalid;
        return plan;
    }

    std::vector<Ring> obstacles;
    for (const Ring &o : obstaclesIn) {
        Ring clean = removeDuplicateVertices(o);
        if ((clean.size() >= 3) && (polygonArea(clean) > 1e-3)) {
            obstacles.push_back(std::move(clean));
        }
    }

    plan.fieldAreaM2 = polygonArea(field);

    const Frame frame(prm.laneBearingDeg);
    const Ring fieldL = frame.toLane(field);
    // Obstacles are handled as their convex hulls: conservative for concave shapes and it
    // guarantees that every transit can be routed around a keep-out zone.
    std::vector<Ring> obstaclesL;
    for (const Ring &o : obstacles) {
        Ring hull = convexHull(frame.toLane(o));
        if (hull.size() >= 3) {
            obstaclesL.push_back(std::move(hull));
        }
    }

    // ---- lane placement -------------------------------------------------
    double xmin = std::numeric_limits<double>::infinity();
    double xmax = -xmin;
    for (const Vec2 &v : fieldL) {
        xmin = std::min(xmin, v.x);
        xmax = std::max(xmax, v.x);
    }
    const double w  = prm.swathWidth;
    const double o0 = std::max(w / 2.0, prm.edgeMargin);
    if (((xmax - xmin) / w) > kMaxLanes) {
        plan.error = PlanError::ParamsInvalid;
        return plan;
    }
    std::vector<double> laneX;
    if ((xmax - xmin) <= 2.0 * o0) {
        laneX.push_back(0.5 * (xmin + xmax));
    } else {
        for (double x = xmin + o0; x <= xmax - o0 + 1e-6; x += w) {
            laneX.push_back(x);
        }
        // Close the last gap without spraying outside the field.
        if (((xmax - o0) - laneX.back()) > 0.25 * w) {
            laneX.push_back(xmax - o0);
        }
    }
    plan.laneCount = static_cast<int>(laneX.size());

    // ---- lane segments ----------------------------------------------------
    std::vector<Segment> segs;
    std::vector<std::vector<int>> byLane(laneX.size());
    for (size_t li = 0; li < laneX.size(); ++li) {
        const double lx = laneX[li];
        IntervalSet keep = normalise(lineThroughPolygon(fieldL, lx));
        IntervalSet cut;
        appendRingBand(cut, fieldL, prm.edgeMargin, lx);
        for (const Ring &o : obstaclesL) {
            for (const Interval &iv : lineThroughPolygon(o, lx)) {
                cut.push_back(iv);
            }
            appendRingBand(cut, o, prm.obstacleMargin, lx);
        }
        keep = subtract(keep, normalise(cut));
        for (const Interval &iv : keep) {
            if ((iv.b - iv.a) >= std::max(prm.minSegment, 0.05)) {
                byLane[li].push_back(static_cast<int>(segs.size()));
                segs.push_back({static_cast<int>(li), lx, iv.a, iv.b});
            }
        }
    }
    if (segs.empty()) {
        plan.error = PlanError::NoCoverage;
        return plan;
    }
    plan.segmentCount = static_cast<int>(segs.size());

    std::vector<Cell> cells = buildCells(segs, byLane);

    // ---- cell ordering ------------------------------------------------------
    const Router router(obstaclesL, prm.obstacleMargin);
    std::vector<bool> done(cells.size(), false);

    bool havePos = false;
    Vec2 pos;
    if (prm.hasEntryHint) {
        pos = frame.toLane(prm.entryHint);
        havePos = true;
    }

    std::vector<PathPoint> pathL;
    auto addPoint = [&pathL](const Vec2 &p, bool spray) {
        if (!pathL.empty() && (dist(pathL.back().p, p) < 1e-3)) {
            pathL.back().sprayToNext = spray;
            return;
        }
        pathL.push_back({p, spray});
    };

    for (size_t step = 0; step < cells.size(); ++step) {
        int    bestCell = -1;
        bool   bestFromLast = false;
        bool   bestTop = false;
        double bestCost = std::numeric_limits<double>::infinity();
        for (size_t ci = 0; ci < cells.size(); ++ci) {
            if (done[ci]) {
                continue;
            }
            const Cell &c = cells[ci];
            for (int fromLast = 0; fromLast < 2; ++fromLast) {
                const Segment &s = segs[fromLast ? c.segs.back() : c.segs.front()];
                for (int top = 0; top < 2; ++top) {
                    const Vec2 entry{s.x, top ? s.y1 : s.y0};
                    double cost;
                    if (havePos) {
                        cost = dist(pos, entry);
                    } else {
                        // No hint: start at the first lane, bottom end.
                        cost = (s.lane * 1e6) + (top ? 1.0 : 0.0) + (fromLast ? 2.0 : 0.0);
                    }
                    if (cost < bestCost - 1e-9) {
                        bestCost = cost;
                        bestCell = static_cast<int>(ci);
                        bestFromLast = (fromLast != 0);
                        bestTop = (top != 0);
                    }
                }
            }
        }
        done[bestCell] = true;
        const Sweep sw = sweepCell(cells[bestCell], segs, bestFromLast, bestTop);
        for (const auto &leg : sw.legs) {
            if (havePos && !pathL.empty()) {
                const std::vector<Vec2> r = router.route(pos, leg.first, plan.routingFallback);
                for (size_t k = 1; k + 1 < r.size(); ++k) {
                    addPoint(r[k], false);
                }
            }
            addPoint(leg.first, true);
            addPoint(leg.second, false);
            pos = leg.second;
            havePos = true;
        }
    }

    // ---- back to the world frame and statistics -----------------------------
    plan.path.reserve(pathL.size());
    for (const PathPoint &pp : pathL) {
        plan.path.push_back({frame.fromLane(pp.p), pp.sprayToNext});
    }

    const double litersPerMetre = (w * prm.doseLPerHa) / 10000.0;
    double litersSoFar = 0.0;
    int    nextRefill  = 1;
    for (size_t i = 0; i + 1 < plan.path.size(); ++i) {
        const Vec2 &a = plan.path[i].p;
        const Vec2 &b = plan.path[i + 1].p;
        const double len = dist(a, b);
        if (plan.path[i].sprayToNext) {
            plan.sprayLengthM += len;
            if (litersPerMetre > 0.0) {
                const double before = litersSoFar;
                litersSoFar += len * litersPerMetre;
                while ((nextRefill * prm.tankLiters) < litersSoFar - 1e-9) {
                    const double t = ((nextRefill * prm.tankLiters) - before) / (litersSoFar - before);
                    plan.refillPoints.push_back(a + (b - a) * t);
                    ++nextRefill;
                }
            }
        } else {
            plan.transitLengthM += len;
        }
    }
    plan.coveredAreaM2   = plan.sprayLengthM * w;
    plan.litersRequired  = plan.sprayLengthM * litersPerMetre;
    plan.flowLPerMin     = prm.doseLPerHa * w * prm.speed * 0.006;
    plan.sprayTimeS      = plan.sprayLengthM / prm.speed;
    plan.transitTimeS    = plan.transitLengthM / prm.transitSpeed;
    plan.refillsRequired = static_cast<int>(plan.refillPoints.size());
    return plan;
}

std::vector<MissionCommand> buildMissionCommands(const SprayPlan &plan)
{
    std::vector<MissionCommand> cmds;
    if ((plan.error != PlanError::None) || plan.path.empty()) {
        return cmds;
    }
    cmds.reserve(plan.path.size() + (2 * static_cast<size_t>(plan.segmentCount)) + 2);
    cmds.push_back({CommandType::ChangeSpeed, {}});
    cmds.push_back({CommandType::SprayerOff, {}});
    for (size_t i = 0; i < plan.path.size(); ++i) {
        const PathPoint &pp = plan.path[i];
        cmds.push_back({CommandType::Waypoint, pp.p});
        const bool prevSpray = (i > 0) && plan.path[i - 1].sprayToNext;
        // The last point never starts a leg, so the pump always ends switched off.
        const bool startsSpray = pp.sprayToNext && (i + 1 < plan.path.size());
        if (startsSpray && !prevSpray) {
            cmds.push_back({CommandType::SprayerOn, {}});
        } else if (!startsSpray && prevSpray) {
            cmds.push_back({CommandType::SprayerOff, {}});
        }
    }
    return cmds;
}

std::vector<GeoPoint> sprayedPositions(const std::vector<StoredMissionItem> &items)
{
    constexpr int kCmdDoSprayer = 216;     // MAV_CMD_DO_SPRAYER

    std::vector<GeoPoint> points;
    bool     sprayOn = false;
    bool     haveLast = false;
    GeoPoint last;

    for (const StoredMissionItem &item : items) {
        if (item.command == kCmdDoSprayer) {
            const bool on = item.param1 > 0.5;
            if (on && !sprayOn && haveLast) {
                points.push_back(last);             // lane start: where the sprayer is switched on
            }
            sprayOn = on;
            continue;
        }
        if (!item.hasPosition) {
            continue;
        }
        const GeoPoint p { item.latitude, item.longitude };
        if (sprayOn) {
            points.push_back(p);
        }
        last     = p;
        haveLast = true;
    }
    return points;
}

} // namespace agri
