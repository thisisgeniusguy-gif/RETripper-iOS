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
        if exitIcons, kind == .roundabout, let icon = exit.flatMap(PodIcon.roundaboutExit) { return icon }
        return kind.icon(leftHandTraffic: leftHandTraffic)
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

    private static func side(_ k: TurnKind) -> Double? {
        switch k {
        case .left, .slightLeft, .sharpLeft: return -1
        case .right, .slightRight, .sharpRight: return 1
        default: return nil
        }
    }

    private static func point(_ pts: [GeoPoint], _ cum: [Double], at along: Double) -> GeoPoint {
        let a = min(max(along, 0), cum.last ?? 0)
        guard let i = cum.firstIndex(where: { $0 >= a }), i > 0 else { return pts[0] }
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
    private var started = false

    init(route: TrackedRoute) { self.route = route }

    /// `course` is the travel direction in degrees, or nil when standing still.
    mutating func update(_ p: GeoPoint, accuracy: Double, course: Double? = nil) -> Status {
        // Searching only near the last position keeps loops and parallel lanes from jumping ahead.
        let window = started ? (progress - 100)...(progress + 1000) : 0...2000
        var best = (score: Double.infinity, offset: Double.infinity, along: progress)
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
            if let course, cos((a.bearing(to: route.points[i]) - course) * .pi / 180) < -0.2 { score += 40 }
            if score < best.score {
                best = (score, offset, route.cumulative[i - 1] + (route.cumulative[i] - route.cumulative[i - 1]) * t)
            }
        }
        if best.offset > max(50, accuracy * 1.5) {
            strayFixes += 1
            if strayFixes >= 4 { return .offRoute }
        } else {
            strayFixes = 0
            started = true
            progress = best.along
        }
        let remaining = route.length - progress
        if started, remaining < 25 { return .arrived }

        let i = route.maneuvers.firstIndex { $0.along > progress + 5 } ?? route.maneuvers.count - 1
        let now = route.maneuvers[i]
        let next = i + 1 < route.maneuvers.count ? route.maneuvers[i + 1] : nil
        return .guiding(Guidance(
            maneuver: now, meters: Int(now.along - progress),
            next: next, nextMeters: next.map { Int($0.along - now.along) },
            remainingMeters: Int(remaining), remainingSeconds: route.duration * remaining / route.length))
    }
}
