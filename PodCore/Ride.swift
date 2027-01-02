// SPDX-License-Identifier: GPL-3.0-or-later
// Counterpart of RideLog.kt and the bike models in Session.kt from Cruizer by neo.
import Foundation

/// Time, distance and speed for one route, from real GPS fixes only.
struct RideStats {
    let start: Date
    private(set) var end: Date?
    private(set) var meters = 0.0
    private(set) var topSpeed = 0.0 // m/s
    private var last: (point: GeoPoint, date: Date)?

    init(start: Date) { self.start = start }

    mutating func add(_ p: GeoPoint, speed: Double, at date: Date) {
        guard end == nil else { return }
        topSpeed = max(topSpeed, speed)
        defer { last = (p, date) }
        // GPS drifts while standing still, so only count movement.
        guard let last, speed > 0.5 else { return }
        let seconds = date.timeIntervalSince(last.date), moved = last.point.distance(to: p)
        // Anything over 180 km/h is a GPS jump.
        if seconds > 0, moved <= 50 * seconds { meters += moved }
    }

    mutating func finish(at date: Date) {
        if end == nil { end = date }
    }

    func seconds(at now: Date) -> Double { max(0, (end ?? now).timeIntervalSince(start)) }

    /// Average in m/s, stops included.
    func averageSpeed(at now: Date) -> Double {
        let s = seconds(at: now)
        return s > 1 ? meters / s : 0
    }

    func litres(kmpl: Double) -> Double { meters / 1000 / max(kmpl, 1) }
}

enum RideFormat {
    static func distance(_ meters: Double, imperial: Bool) -> String {
        imperial ? String(format: "%.1f mi", meters / 1609.344) : String(format: "%.1f km", meters / 1000)
    }

    static func speed(_ mps: Double, imperial: Bool) -> String {
        imperial ? "\(Int((mps * 2.23694).rounded())) mph" : "\(Int((mps * 3.6).rounded())) km/h"
    }

    static func time(_ seconds: Double) -> String {
        let s = Int(seconds)
        return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    /// "41 min" or "1 h 5 min".
    static func short(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded())
        return m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min"
    }

    /// Gallons and mpg are US units, as in Cruizer.
    static func fuel(_ litres: Double, imperial: Bool) -> String {
        imperial ? String(format: "%.2f gal", litres * 0.264172) : String(format: "%.2f L", litres)
    }

    static func economy(_ kmpl: Double, imperial: Bool) -> String {
        imperial ? String(format: "%.1f mpg", kmpl * 2.35215) : String(format: "%.1f km/L", kmpl)
    }
}

/// Average fuel economy figures are Cruizer's.
enum BikeModel: String, Codable, CaseIterable {
    case hunter350 = "Hunter 350", classic350 = "Classic 350", meteor350 = "Meteor 350", bullet350 = "Bullet 350"
    case himalayan450 = "Himalayan 450", guerrilla450 = "Guerrilla 450", himalayan411 = "Himalayan 411 / Scram"
    case interceptor650 = "Interceptor 650", continentalGT650 = "Continental GT 650"
    case superMeteor650 = "Super Meteor 650", shotgun650 = "Shotgun 650", classic650 = "Classic 650 / Bear"
    case custom = "Custom"

    var kmpl: Double {
        switch self {
        case .hunter350: return 36.2
        case .classic350: return 37.7
        case .meteor350: return 36.5
        case .bullet350: return 37.0
        case .himalayan450: return 30.0
        case .guerrilla450: return 29.5
        case .himalayan411: return 32.0
        case .interceptor650, .classic650: return 24.0
        case .continentalGT650: return 25.0
        case .superMeteor650, .shotgun650: return 23.5
        case .custom: return 35.0
        }
    }
}

struct Bike: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var model = BikeModel.hunter350
    var customKmpl = BikeModel.custom.kmpl
    /// The Pod paired with this bike.
    var podID: UUID?

    var kmpl: Double { model == .custom ? min(max(customKmpl, 1), 200) : model.kmpl }
}
