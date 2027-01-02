// SPDX-License-Identifier: GPL-3.0-or-later
// Swift port of PodProtocol.kt / Icons.kt from Cruizer by neo and the RE Tripper fork.
import Foundation

enum PodIcon {
    static let destination = 0x00
    static let mergeRight = 0x03, mergeLeft = 0x04
    static let forkRight = 0x05, forkLeft = 0x06
    static let offRampRight = 0x07, offRampLeft = 0x08
    static let straight = 0x09
    static let roundaboutClockwise = 0x0A, roundaboutCounterclockwise = 0x31
    static let left = 0x14, right = 0x15
    static let sharpLeft = 0x16, sharpRight = 0x17
    static let slightLeft = 0x18, slightRight = 0x19
    static let uTurnClockwise = 0x1A, uTurnCounterclockwise = 0x3D
    static let merge = 0x1B
    static let reroute = 0x1C
    static let keepLeft = 0x2B, keepRight = 0x2C
    static let depart = 0x3C
    static let ferry = 0x3E
    static let routeStarted = 0x45

    /// Roundabout icon with the exit number. OpenTripper photographed 0x0B...0x13 on a Hunter 350.
    static func roundaboutExit(_ exit: Int, leftHandTraffic: Bool) -> Int? {
        (1...9).contains(exit) ? (leftHandTraffic ? 0x0A : 0x31) + exit : nil
    }
}

enum PodProtocol {
    static let serviceUUID = "01FF0100-BA5E-F4EE-5CA1-EB1E5E4B1CE0"
    static let characteristicUUID = "01FF0101-BA5E-F4EE-5CA1-EB1E5E4B1CE0"

    static let pairNew = frame([0x21, 0x01])
    static let resume = frame([0x21, 0x00])
    static let ping = frame([0x03])
    /// Phone-call overlay. The Pod shows it while it keeps arriving.
    static let call = frame([0x40, 0x05])

    /// CRC-16/CCITT-FALSE.
    static func crc16(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for b in bytes {
            crc ^= UInt16(b) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1
            }
        }
        return crc
    }

    /// Pads to 18 bytes and appends the big-endian CRC, giving a 20-byte frame.
    static func frame(_ body: [UInt8]) -> [UInt8] {
        precondition(body.count <= 18)
        let payload = body + [UInt8](repeating: 0, count: 18 - body.count)
        let crc = crc16(payload)
        return payload + [UInt8(crc >> 8), UInt8(crc & 0xFF)]
    }

    /// Returns nil unless the PIN is exactly six ASCII digits.
    static func pin(_ pin: String) -> [UInt8]? {
        let digits = Array(pin.utf8)
        guard digits.count == 6, digits.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return frame([0x20] + digits)
    }

    static func setTime(hour: Int, minute: Int, twelveHour: Bool) -> [UInt8] {
        frame([0x50, hourByte(hour, twelveHour: twelveHour), UInt8(minute)])
    }

    /// Low 6 bits hour, top 2 bits format: 0 = 24 h, 1 = AM, 2 = PM.
    private static func hourByte(_ hour: Int, twelveHour: Bool) -> UInt8 {
        guard twelveHour else { return UInt8(hour & 0x3F) }
        let h = hour % 12 == 0 ? 12 : hour % 12
        return UInt8(h | ((hour < 12 ? 1 : 2) << 6))
    }

    struct Distance: Equatable {
        let value: Int
        let unit: Int // 1 = m, 2 = m/100, 3 = miles x10, 4 = feet

        init(meters: Int, imperial: Bool) {
            let m = min(max(meters, 0), 6_000_000)
            let step = m <= 100 ? 10 : 50
            let rounded = (m + step - 1) / step * step
            if !imperial {
                (value, unit) = rounded <= 999 ? (rounded, 1) : (rounded / 100, 2)
            } else {
                let feet = Int(Double(rounded) * 3.281)
                (value, unit) = feet > 550
                    ? (Int((Double(m) * 6.21371192E-4 * 10).rounded()), 3) : (feet, 4)
            }
        }

        var label: String {
            switch unit {
            case 1: return "\(value) m"
            case 2: return String(format: "%.1f km", Double(value) / 10)
            case 3: return String(format: "%.1f mi", Double(value) / 10)
            default: return "\(value) ft"
            }
        }

        var high: UInt8 { UInt8((value >> 8) & 0xFF) }
        var low: UInt8 { UInt8(value & 0xFF) }
    }

    enum Bottom: Equatable {
        case arrival(hour: Int, minute: Int, twelveHour: Bool)
        case remaining(meters: Int, imperial: Bool)
        case blank

        /// For the alternating bottom line: which half of the cycle `date` falls in.
        static func showsArrival(at date: Date, every seconds: Int) -> Bool {
            Int(date.timeIntervalSince1970) / max(seconds, 1) % 2 == 0
        }

        var bytes: [UInt8] {
            switch self {
            case let .arrival(hour, minute, twelveHour):
                return [hourByte(hour, twelveHour: twelveHour), UInt8(minute), 0]
            case let .remaining(meters, imperial):
                let d = Distance(meters: meters, imperial: imperial)
                return [d.high, d.low, UInt8(d.unit)]
            case .blank:
                return [0xFF, 0xFF, 0xFF]
            }
        }
    }

    static func intensity(meters: Int, icon: Int) -> Int {
        let keep = icon == PodIcon.keepLeft || icon == PodIcon.keepRight
        switch meters {
        case ..<21: return 4
        case ..<41: return keep ? 4 : 3
        case ..<61: return keep ? 4 : 2
        case ..<81: return keep ? 4 : 1
        case ..<101: return keep ? 4 : 0
        case ..<501: return 5
        default: return 6
        }
    }

    static func navigation(icon: Int, meters: Int, imperial: Bool, nextIcon: Int?, nextMeters: Int?,
                           bottom: Bottom, night: Bool, hasExit: Bool = false,
                           nextEarly: Bool = false) -> [UInt8] {
        let d = Distance(meters: meters, imperial: imperial)
        let level = intensity(meters: meters, icon: icon)
        let next = nextMeters.map { Distance(meters: $0, imperial: imperial) }
        // The Pod normally gets the "then" arrow within 100 m of the turn; `nextEarly` makes that 500 m.
        let showNext = nextIcon != nil && (level < 5 || nextEarly && level == 5)
        var p: [UInt8] = [0x10, 0x11, UInt8(icon & 0xFF), d.high, d.low, UInt8(d.unit),
                          UInt8(level << 4 | (night ? 1 : 0))]
        p.append(showNext ? UInt8(nextIcon! & 0xFF) : 0xFF)
        if showNext, let next { p += [next.high, next.low] } else { p += [0xFF, 0xFF] }
        p.append(UInt8((next?.unit ?? 0xF) << 4 | (hasExit ? 2 : 1)))
        return frame(p + bottom.bytes)
    }

    static func status(icon: Int, night: Bool) -> [UInt8] {
        frame([0x10, 0x11, UInt8(icon & 0xFF), 0, 0, 1, night ? 1 : 0, 0xFF, 0, 0, 0x41, 0xFF, 0xFF, 0xFF])
    }

    /// PIN verdict from the Pod: true = accepted, false = rejected, nil = something else.
    static func pinReply(_ bytes: [UInt8]) -> Bool? {
        guard bytes.count >= 2, bytes[0] == 0x20, bytes[1] <= 1 else { return nil }
        return bytes[1] == 1
    }
}
