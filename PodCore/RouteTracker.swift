// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

struct GeoPoint: Equatable {
    var lat: Double
    var lon: Double

    func distance(to o: GeoPoint) -> Double {
        let (x, y) = offset(to: o)
        return (x * x + y * y).squareRoot()
    }

    /// Metres east and north. Flat-earth maths, accurate enough between neighbouring route points.
    func offset(to o: GeoPoint) -> (x: Double, y: Double) {
        let k = 111_320.0
        return ((o.lon - lon) * k * cos((lat + o.lat) / 2 * .pi / 180), (o.lat - lat) * k)
    }

    func bearing(to o: GeoPoint) -> Double {
        let (x, y) = offset(to: o)
        return atan2(x, y) * 180 / .pi
    }
}

struct RouteStep {
    let instruction: String
    let points: [GeoPoint]
}

struct Maneuver {
    let kind: TurnKind
    let exit: Int?
    let instruction: String
    let along: Double // metres from the route start

    func icon(leftHandTraffic: Bool, exitIcons: Bool) -> Int {
        if exitIcons, kind == .roundabout, let exit,
           let icon = PodIcon.roundaboutExit(exit, leftHandTraffic: leftHandTraffic) { return icon }
        return kind.icon(leftHandTraffic: leftHandTraffic)
    }
}

/// A bend in the road itself, not a junction.
struct Curve: Equatable {
    let along: Double
    let angle: Double // degrees, right positive

    var icon: Int {
        abs(angle) < 70 ? (angle < 0 ? PodIcon.slightLeft : PodIcon.slightRight)
                        : (angle < 0 ? PodIcon.left : PodIcon.right)
    }
}

/// A route flattened to one line, with every maneuver placed on it.
struct TrackedRoute {
    let points: [GeoPoint]
    let cumulative: [Double]
    let maneuvers: [Maneuver]
    let duration: Double
    var length: Double { cumulative.last ?? 0 }

    init?(steps: [RouteStep], duration: Double) {
        var pts: [GeoPoint] = []
        var cum: [Double] = []
        var spans: [(start: Double, end: Double, text: String)] = []
        for step in steps {
            let start = cum.last ?? 0
            for p in step.points where pts.last != p {
                cum.append(pts.last.map { cum.last! + $0.distance(to: p) } ?? 0)
                pts.append(p)
            }
            spans.append((start, cum.last ?? 0, step.instruction))
        }
        guard pts.count >= 2, let length = cum.last, length > 0 else { return nil }
        points = pts
        cumulative = cum
        self.duration = duration

        // Apple doesn't document whether an instruction applies where its step starts or ends.
        // Compare the left/right wording with the bends in the line and use whichever fits.
        func bend(_ at: Double) -> Double { TrackedRoute.bend(pts, cum, at: at) }
        var startVotes = 0, endVotes = 0
        for s in spans {
            guard let k = ManeuverParser.parse(s.text)?.kind, let sign = TrackedRoute.side(k) else { continue }
            if bend(s.start) * sign > 20 { startVotes += 1 }
            if bend(s.end) * sign > 20 { endVotes += 1 }
        }
        let lastStep = spans.last.map { $0.end - $0.start } ?? 0
        let atEnd = startVotes == endVotes ? lastStep > 5 : endVotes > startVotes

        var list: [Maneuver] = []
        for s in spans where !s.text.isEmpty {
            let at = atEnd ? s.end : s.start
            guard at > 1, at < length - 1 else { continue } // departure and arrival are handled separately
            let parsed = ManeuverParser.parse(s.text)
            if parsed?.kind == .destination { continue }
            list.append(Maneuver(kind: parsed?.kind ?? ManeuverParser.kind(forAngle: bend(at)),
                                 exit: parsed?.exit, instruction: s.text, along: at))
        }
        list.append(Maneuver(kind: .destination, exit: nil, instruction: "Arrive at your destination", along: length))
        maneuvers = list
    }

    func point(at along: Double) -> GeoPoint { TrackedRoute.point(points, cumulative, at: along) }

    /// First real bend between two points of the route, ignoring those that belong to a junction.
    func curve(from start: Double, to end: Double) -> Curve? {
        // Fixed 10 m grid, so the answer doesn't flicker as the bike moves.
        var at = (max(start, 0) / 10).rounded(.up) * 10
        var best: Curve?
        while at <= min(end, length - 30) || best != nil {
            let angle = at < length - 1 ? TrackedRoute.bend(points, cumulative, at: at) : 0
            if abs(angle) >= 35, best.map({ $0.angle * angle > 0 }) ?? true {
                if abs(angle) > abs(best?.angle ?? 0) { best = Curve(along: at, angle: angle) }
            } else if let found = best {
                if !maneuvers.contains(where: { abs($0.along - found.along) < 60 }) { return found }
                best = nil
            }
            at += 10
        }
        return nil
    }

    private static func side(_ k: TurnKind) -> Double? {
        switch k {
        case .left, .slightLeft, .sharpLeft: return -1
        case .right, .slightRight, .sharpRight: return 1
        default: return nil
        }
    }

    private static func point(_ pts: [GeoPoint], _ cum: [Double], at along: Double) -> GeoPoint {
        let a = min(max(along, 0), cum.last ?? 0)
        var low = 0, i = cum.count - 1 // first index with cum[i] >= a
        while low < i { let mid = (low + i) / 2; if cum[mid] >= a { i = mid } else { low = mid + 1 } }
        guard i > 0 else { return pts[0] }
        let span = cum[i] - cum[i - 1]
        let t = span > 0 ? (a - cum[i - 1]) / span : 0
        return GeoPoint(lat: pts[i - 1].lat + (pts[i].lat - pts[i - 1].lat) * t,
                        lon: pts[i - 1].lon + (pts[i].lon - pts[i - 1].lon) * t)
    }

    private static func bend(_ pts: [GeoPoint], _ cum: [Double], at: Double) -> Double {
        guard at > 1, at < (cum.last ?? 0) - 1 else { return 0 }
        let here = point(pts, cum, at: at)
        let d = point(pts, cum, at: at - 20).bearing(to: here) - here.bearing(to: point(pts, cum, at: at + 20))
        var a = (-d).truncatingRemainder(dividingBy: 360)
        if a > 180 { a -= 360 }
        if a < -180 { a += 360 }
        return a
    }
}

struct Guidance {
    let maneuver: Maneuver
    let meters: Int
    let next: Maneuver?
    let nextMeters: Int?
    let remainingMeters: Int
    let remainingSeconds: Double
    let curve: Curve?
    let curveMeters: Int?
    let wrongWay: Bool
}

/// Follows GPS fixes along a route.
struct RouteTracker {
    enum Status {
        case guiding(Guidance)
        case offRoute
        case arrived
    }

    let route: TrackedRoute
    private(set) var progress = 0.0
    private var strayFixes = 0
    private var backwardFixes = 0
    private var started = false

    init(route: TrackedRoute) { self.route = route }

    /// `course` is the travel direction in degrees, or nil when standing still.
    mutating func update(_ p: GeoPoint, accuracy: Double, course: Double? = nil) -> Status {
        // Searching only near the last position keeps loops and parallel lanes from jumping ahead.
        let window = started ? (progress - 100)...(progress + 1000) : 0...2000
        var best = (score: Double.infinity, offset: Double.infinity, along: progress, bearing: 0.0)
        for i in 1..<route.points.count {
            guard route.cumulative[i] >= window.lowerBound, route.cumulative[i - 1] <= window.upperBound else { continue }
            let a = route.points[i - 1]
            let v = a.offset(to: route.points[i]), w = a.offset(to: p)
            let len2 = v.x * v.x + v.y * v.y
            let t = len2 > 0 ? min(max((w.x * v.x + w.y * v.y) / len2, 0), 1) : 0
            let dx = w.x - v.x * t, dy = w.y - v.y * t
            let offset = (dx * dx + dy * dy).squareRoot()
            // After a U-turn both directions share a road, so prefer the one being ridden.
            var score = offset
            let bearing = a.bearing(to: route.points[i])
            if let course, agreement(bearing, course) < -0.2 { score += 40 }
            if score < best.score {
                best = (score, offset, route.cumulative[i - 1] + (route.cumulative[i] - route.cumulative[i - 1]) * t, bearing)
            }
        }
        // Leaving the line in a different direction from the road ahead is a wrong turn, so react
        // sooner than for a plain GPS wobble.
        let ahead = route.point(at: best.along).bearing(to: route.point(at: best.along + 20))
        let diverging = course.map { agreement(ahead, $0) < 0.7 } ?? false
        if best.offset > max(50, accuracy * 1.5) || (diverging && best.offset > max(25, accuracy)) {
            strayFixes += diverging ? 2 : 1
            if strayFixes >= 4 { return .offRoute }
        } else {
            strayFixes = 0
            started = true
            progress = best.along
        }
        if let course { backwardFixes = agreement(best.bearing, course) < -0.5 ? backwardFixes + 1 : 0 }
        let remaining = route.length - progress
        if started, remaining < 25 { return .arrived }

        let i = route.maneuvers.firstIndex { $0.along > progress + 5 } ?? route.maneuvers.count - 1
        let now = route.maneuvers[i]
        let next = i + 1 < route.maneuvers.count ? route.maneuvers[i + 1] : nil
        let curve = route.curve(from: progress, to: min(progress + 200, now.along - 60))
        return .guiding(Guidance(
            maneuver: now, meters: Int(now.along - progress),
            next: next, nextMeters: next.map { Int($0.along - now.along) },
            remainingMeters: Int(remaining), remainingSeconds: route.duration * remaining / route.length,
            curve: curve, curveMeters: curve.map { Int($0.along - progress) },
            wrongWay: backwardFixes >= 3))
    }

    /// 1 = same direction, 0 = at right angles, -1 = opposite.
    private func agreement(_ a: Double, _ b: Double) -> Double { cos((a - b) * .pi / 180) }
}
