// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

struct TripPoint: Codable, Equatable {
    var time: Date
    var lat: Double
    var lon: Double
    var altitude: Double?
    var speed: Double // m/s

    var geo: GeoPoint { GeoPoint(lat: lat, lon: lon) }
}

/// What the list needs. The points live in a file of their own, so the list stays quick.
struct Trip: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    let start: Date
    var end: Date
    var meters: Double
    var topSpeed: Double
    var bikeName: String
    var kmpl: Double
    /// A few points scaled to 0...1, for the small drawing in the list.
    var sketch: [[Double]]

    var seconds: Double { max(0, end.timeIntervalSince(start)) }
    var averageSpeed: Double { seconds > 1 ? meters / seconds : 0 }
    var litres: Double { meters / 1000 / max(kmpl, 1) }

    /// Shorter than this is a false start, not a ride.
    static let minimumMeters = 100.0

    static func sketch(of points: [TripPoint], count: Int = 24) -> [[Double]] {
        guard points.count > 1, let first = points.first else { return [] }
        let step = Double(points.count - 1) / Double(min(count, points.count) - 1)
        let xy = (0..<min(count, points.count)).map { first.geo.offset(to: points[Int((Double($0) * step).rounded())].geo) }
        let minX = xy.map(\.x).min()!, maxX = xy.map(\.x).max()!
        let minY = xy.map(\.y).min()!, maxY = xy.map(\.y).max()!
        let size = max(maxX - minX, maxY - minY, 1)
        let padX = (size - (maxX - minX)) / 2, padY = (size - (maxY - minY)) / 2
        return xy.map { [($0.x - minX + padX) / size, 1 - ($0.y - minY + padY) / size] }
    }
}

struct TripMonth: Identifiable, Equatable {
    let id: Date // first moment of the month
    let trips: [Trip]
    var meters: Double { trips.reduce(0) { $0 + $1.meters } }

    /// Newest first.
    static func group(_ trips: [Trip], calendar: Calendar = .current) -> [TripMonth] {
        Dictionary(grouping: trips) { calendar.dateInterval(of: .month, for: $0.start)?.start ?? $0.start }
            .map { TripMonth(id: $0.key, trips: $0.value.sorted { $0.start > $1.start }) }
            .sorted { $0.id > $1.id }
    }
}

/// Collects GPS fixes for a trip and leaves out ones that add nothing.
struct TripRecorder {
    let id = UUID()
    private(set) var points: [TripPoint] = []

    mutating func add(_ p: TripPoint) {
        if let last = points.last {
            let seconds = p.time.timeIntervalSince(last.time)
            guard seconds > 0 else { return }
            let moved = last.geo.distance(to: p.geo)
            guard moved <= 50 * seconds else { return } // GPS jump
            guard moved >= 8 || seconds >= 10 else { return }
        }
        points.append(p)
    }
}

/// Looks up where the bike was at any moment of a saved trip.
struct Replay {
    struct Moment: Equatable {
        let point: GeoPoint
        let time: Date
        let speed: Double
        let meters: Double
        let course: Double
        let index: Int
    }

    let points: [TripPoint]
    private let cumulative: [Double]
    var duration: Double { points.last!.time.timeIntervalSince(points[0].time) }
    var meters: Double { cumulative.last! }

    init?(points: [TripPoint]) {
        guard points.count > 1, points.last!.time > points[0].time else { return nil }
        self.points = points
        var total = 0.0
        cumulative = [0] + (1..<points.count).map {
            total += points[$0 - 1].geo.distance(to: points[$0].geo)
            return total
        }
    }

    func moment(at seconds: Double) -> Moment {
        let time = points[0].time.addingTimeInterval(min(max(seconds, 0), duration))
        var low = 1, high = points.count - 1 // first point at or after `time`
        while low < high { let mid = (low + high) / 2; if points[mid].time >= time { high = mid } else { low = mid + 1 } }
        let a = points[low - 1], b = points[low]
        let span = b.time.timeIntervalSince(a.time)
        let t = span > 0 ? min(max(time.timeIntervalSince(a.time) / span, 0), 1) : 0
        // Standing still gives no direction, so look back for the last real movement.
        var i = low
        while i > 1, points[i - 1].geo.distance(to: points[i].geo) < 1 { i -= 1 }
        return Moment(point: GeoPoint(lat: a.lat + (b.lat - a.lat) * t, lon: a.lon + (b.lon - a.lon) * t),
                      time: time, speed: a.speed + (b.speed - a.speed) * t,
                      meters: cumulative[low - 1] + (cumulative[low] - cumulative[low - 1]) * t,
                      course: points[i - 1].geo.bearing(to: points[i].geo), index: low)
    }

    /// Evenly spaced speeds for the chart.
    func speeds(count: Int) -> [Double] {
        (0..<count).map { moment(at: duration * Double($0) / Double(max(count - 1, 1))).speed }
    }
}

enum GPX {
    /// Drops everything near both ends, so a shared file doesn't show where the rider lives.
    static func hidingEnds(_ points: [TripPoint], meters: Double) -> [TripPoint] {
        guard let first = points.first?.geo, let last = points.last?.geo,
              let from = points.firstIndex(where: { $0.geo.distance(to: first) > meters }),
              let to = points.lastIndex(where: { $0.geo.distance(to: last) > meters }), from < to
        else { return [] }
        return Array(points[from...to])
    }

    static func file(name: String, points: [TripPoint]) -> String {
        let iso = ISO8601DateFormatter()
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="RE Tripper" xmlns="http://www.topografix.com/GPX/1/1">
        <trk><name>\(escape(name))</name><trkseg>

        """
        for p in points {
            out += String(format: "<trkpt lat=\"%.6f\" lon=\"%.6f\">", locale: Locale(identifier: "en_US_POSIX"), p.lat, p.lon)
            if let a = p.altitude { out += String(format: "<ele>%.1f</ele>", locale: Locale(identifier: "en_US_POSIX"), a) }
            out += "<time>\(iso.string(from: p.time))</time></trkpt>\n"
        }
        return out + "</trkseg></trk>\n</gpx>\n"
    }

    static func fileName(_ name: String, date: Date, timeZone: TimeZone = .current) -> String {
        let safe = name.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == " " || $0 == "-" ? String($0) : " " }
            .joined().split(separator: " ").joined(separator: " ")
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd"
        return "\(safe.isEmpty ? "Ride" : String(safe.prefix(60))) \(f.string(from: date)).gpx"
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
