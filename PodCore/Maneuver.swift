// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

enum TurnKind: Equatable {
    case depart, straight, left, right, slightLeft, slightRight, sharpLeft, sharpRight
    case keepLeft, keepRight, uTurn, mergeLeft, mergeRight, merge, forkLeft, forkRight
    case exitLeft, exitRight, roundabout, ferry, destination

    /// `leftHandTraffic` is true in India: roundabouts and U-turns run clockwise.
    func icon(leftHandTraffic: Bool) -> Int {
        switch self {
        case .depart: return PodIcon.depart
        case .straight: return PodIcon.straight
        case .left: return PodIcon.left
        case .right: return PodIcon.right
        case .slightLeft: return PodIcon.slightLeft
        case .slightRight: return PodIcon.slightRight
        case .sharpLeft: return PodIcon.sharpLeft
        case .sharpRight: return PodIcon.sharpRight
        case .keepLeft: return PodIcon.keepLeft
        case .keepRight: return PodIcon.keepRight
        case .uTurn: return leftHandTraffic ? PodIcon.uTurnClockwise : PodIcon.uTurnCounterclockwise
        case .mergeLeft: return PodIcon.mergeLeft
        case .mergeRight: return PodIcon.mergeRight
        case .merge: return PodIcon.merge
        case .forkLeft: return PodIcon.forkLeft
        case .forkRight: return PodIcon.forkRight
        case .exitLeft: return PodIcon.offRampLeft
        case .exitRight: return PodIcon.offRampRight
        case .roundabout:
            return leftHandTraffic ? PodIcon.roundaboutClockwise : PodIcon.roundaboutCounterclockwise
        case .ferry: return PodIcon.ferry
        case .destination: return PodIcon.destination
        }
    }

    /// SF Symbol for the phone dashboard.
    var symbol: String {
        switch self {
        case .depart, .straight: return "arrow.up"
        case .left, .sharpLeft: return "arrow.turn.up.left"
        case .right, .sharpRight: return "arrow.turn.up.right"
        case .slightLeft, .keepLeft, .forkLeft, .exitLeft, .mergeLeft: return "arrow.up.left"
        case .slightRight, .keepRight, .forkRight, .exitRight, .mergeRight: return "arrow.up.right"
        case .uTurn: return "arrow.uturn.down"
        case .merge: return "arrow.triangle.merge"
        case .roundabout: return "arrow.triangle.2.circlepath"
        case .ferry: return "ferry.fill"
        case .destination: return "flag.checkered"
        }
    }
}

enum ManeuverParser {
    /// Reads an English instruction. Returns nil if it names no maneuver, so the caller can use geometry.
    static func parse(_ instruction: String) -> (kind: TurnKind, exit: Int?)? {
        let text = instruction.lowercased()
        if has(text, "destination") || has(text, "arrive") { return (.destination, nil) }
        // Drop the road name: "Turn right onto Left Bank Road" is a right turn.
        var action = text
        for separator in [" onto ", " toward ", " towards ", " on "] {
            if let r = action.range(of: separator) { action = String(action[..<r.lowerBound]) }
        }
        if has(action, "roundabout") || has(action, "rotary") || action.contains("traffic circle") {
            return (.roundabout, exitNumber(text))
        }
        if has(action, "u-turn") || action.contains("u turn") { return (.uTurn, nil) }
        if has(action, "ferry") { return (.ferry, nil) }
        let left = has(action, "left"), right = has(action, "right")
        guard left != right else {
            if has(action, "merge") { return (.merge, nil) }
            if has(action, "continue") || has(action, "straight") { return (.straight, nil) }
            return nil
        }
        if has(action, "merge") { return (left ? .mergeLeft : .mergeRight, nil) }
        if has(action, "fork") { return (left ? .forkLeft : .forkRight, nil) }
        if has(action, "exit") || has(action, "ramp") { return (left ? .exitLeft : .exitRight, nil) }
        if has(action, "keep") || has(action, "stay") { return (left ? .keepLeft : .keepRight, nil) }
        if has(action, "sharp") { return (left ? .sharpLeft : .sharpRight, nil) }
        if has(action, "slight") || has(action, "slightly") || has(action, "bear") {
            return (left ? .slightLeft : .slightRight, nil)
        }
        return (left ? .left : .right, nil)
    }

    /// The short text for the screen: the road being joined, since the arrow already shows the turn.
    static func shortText(_ instruction: String) -> String {
        for separator in [" onto ", " toward ", " towards "] {
            if let r = instruction.range(of: separator, options: .caseInsensitive) {
                let road = instruction[r.upperBound...].trimmingCharacters(in: .whitespaces)
                if !road.isEmpty { return road }
            }
        }
        return instruction
    }

    /// Signed bend in degrees, right positive.
    static func kind(forAngle a: Double) -> TurnKind {
        switch abs(a) {
        case ..<20: return .straight
        case ..<50: return a < 0 ? .slightLeft : .slightRight
        case ..<120: return a < 0 ? .left : .right
        case ..<160: return a < 0 ? .sharpLeft : .sharpRight
        default: return .uTurn
        }
    }

    private static func has(_ text: String, _ word: String) -> Bool {
        text.range(of: "\\b\(word)\\b", options: .regularExpression) != nil
    }

    private static func exitNumber(_ text: String) -> Int? {
        let words = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth"]
        for (i, w) in words.enumerated() where has(text, "\(w) exit") { return i + 1 }
        guard let r = text.range(of: "\\b[1-9](?=(st|nd|rd|th) exit)", options: .regularExpression) else { return nil }
        return Int(text[r])
    }
}
