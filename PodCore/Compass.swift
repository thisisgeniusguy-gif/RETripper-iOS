// SPDX-License-Identifier: GPL-3.0-or-later
// The compass screen was documented by wazetripper (Apache-2.0), which tested it on a Pod.
import Foundation

enum CompassPoint: Int, CaseIterable {
    case n, ne, e, se, s, sw, w, nw

    var label: String { ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][rawValue] }
    var podByte: UInt8 { [0x10, 0x50, 0x20, 0x70, 0x40, 0x80, 0x30, 0x60][rawValue] }

    /// `previous` holds its place for 10 extra degrees, so the needle doesn't flicker at a boundary.
    static func from(course: Double, previous: CompassPoint?) -> CompassPoint {
        let c = (course.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        if let previous {
            let gap = abs(c - Double(previous.rawValue) * 45)
            if min(gap, 360 - gap) <= 32.5 { return previous }
        }
        return CompassPoint(rawValue: Int(((c + 22.5) / 45).rounded(.down)) % 8)!
    }
}

extension PodProtocol {
    static func compass(_ direction: CompassPoint, night: Bool) -> [UInt8] {
        frame([0x10, 0x11, 0x41, 0, 0, 0, night ? 1 : 0, 0xFF, 0, 0, 0, 0xFF, 0xFF, 0xFF, direction.podByte])
    }
}
