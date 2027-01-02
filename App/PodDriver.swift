// SPDX-License-Identifier: GPL-3.0-or-later
// Counterpart of the 1 Hz loop in PodService.kt.
import Combine
import Foundation
import UIKit

/// Turns navigation state into Pod frames once a second. The steady stream also feeds the Pod's watchdog.
final class PodDriver: ObservableObject {
    let link = PodLink()
    let nav = Navigator()
    let garage: Garage
    private let calls = CallWatcher()

    /// Icon code being tried from the Settings screen, if any.
    @Published var testIcon: Int?

    let trips = TripStore()
    /// Direction on the Pod's compass, or nil when it shows something else.
    @Published private(set) var compass: CompassPoint?
    private var arrivalTicks = 0
    private var timer: Timer?
    private var idleTicks = 0
    private var splashShown = false

    private var defaults: UserDefaults { .standard }

    init() {
        garage = Garage(pairedPod: link.savedID)
        defaults.register(defaults: ["voice": true, "avoidHighways": true, "twelveHour": true,
                                     "leftHandTraffic": true, "bottomLine": "arrival", "cycleSeconds": 5,
                                     "nightMode": "auto", "callAlert": true, "curves": true, "exitIcons": true,
                                     "podIdle": "compass"])
        nav.onTrip = { [weak self] id, name, ride, points in self?.saveTrip(id, name, ride, points) }
        garage.onSelect = { [weak self] in self?.link.use(pod: $0) }
        link.onPodChanged = { [weak self] in self?.garage.setPod($0) }
        link.onReady = { [weak self] in
            self?.splashShown = false
            self?.sendClock()
        }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func saveTrip(_ id: UUID, _ name: String, _ ride: RideStats, _ points: [TripPoint]) {
        let bike = garage.active
        trips.save(Trip(id: id, name: name, start: ride.start, end: ride.end ?? Date(), meters: ride.meters, topSpeed: ride.topSpeed,
                        bikeName: bike.name, kmpl: bike.kmpl, sketch: Trip.sketch(of: points)), points: points)
    }

    func sendClock() {
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        link.send(PodProtocol.setTime(hour: now.hour ?? 0, minute: now.minute ?? 0,
                                      twelveHour: defaults.bool(forKey: "twelveHour")))
    }

    var isNight: Bool {
        switch defaults.string(forKey: "nightMode") {
        case "day": return false
        case "night": return true
        default: return sunIsDown
        }
    }

    /// For the phone map, which has its own day and night setting.
    var sunIsDown: Bool { nav.position.map { Sun.isNight(at: $0, date: Date()) } ?? false }

    func bottomLine(_ g: Guidance) -> PodProtocol.Bottom {
        let mode = defaults.string(forKey: "bottomLine")
        let showArrival = mode == "cycle"
            ? PodProtocol.Bottom.showsArrival(at: Date(), every: defaults.integer(forKey: "cycleSeconds"))
            : mode != "remaining"
        if !showArrival {
            return .remaining(meters: g.remainingMeters, imperial: defaults.bool(forKey: "imperial"))
        }
        let t = Calendar.current.dateComponents([.hour, .minute], from: Date().addingTimeInterval(g.remainingSeconds))
        return .arrival(hour: t.hour ?? 0, minute: t.minute ?? 0, twelveHour: defaults.bool(forKey: "twelveHour"))
    }

    private func tick() {
        nav.tick()
        guard link.state == .connected else {
            if compass != nil { compass = nil }
            return
        }
        guard !link.awaitingPin else { return ping() }
        let imperial = defaults.bool(forKey: "imperial")

        if let testIcon {
            link.send(PodProtocol.navigation(icon: testIcon, meters: 100, imperial: imperial, nextIcon: nil,
                                             nextMeters: nil, bottom: .blank, night: isNight))
            return
        }
        // Once a call is answered, directions matter more than the call screen.
        if defaults.bool(forKey: "callAlert"), calls.ringing || (calls.talking && nav.phase != .guiding) {
            link.send(PodProtocol.call)
            return
        }
        switch nav.phase {
        case .idle:
            splashShown = false
            arrivalTicks = 0
            idleScreen()
        case .routing:
            link.send(PodProtocol.status(icon: PodIcon.routeStarted, night: isNight))
        case .arrived:
            splashShown = false
            arrivalTicks += 1
            guard arrivalTicks <= 5 else { return idleScreen() }
            link.send(PodProtocol.navigation(icon: PodIcon.destination, meters: 0, imperial: imperial, nextIcon: nil,
                                             nextMeters: nil, bottom: .blank, night: isNight))
        case .guiding:
            arrivalTicks = 0
            if compass != nil { compass = nil }
            if nav.alert == .wrongTurn || nav.rerouting {
                link.send(PodProtocol.status(icon: PodIcon.reroute, night: isNight))
            } else if nav.alert == .wrongWay {
                // No distance: the rider decides where turning is safe.
                let left = defaults.bool(forKey: "leftHandTraffic")
                link.send(PodProtocol.status(icon: TurnKind.uTurn.icon(leftHandTraffic: left), night: isNight))
            } else if !splashShown {
                splashShown = true
                link.send(PodProtocol.status(icon: PodIcon.routeStarted, night: isNight))
            } else if let g = nav.guidance {
                let left = defaults.bool(forKey: "leftHandTraffic"), exits = defaults.bool(forKey: "exitIcons")
                if defaults.bool(forKey: "curves"), let curve = g.curve, let meters = g.curveMeters {
                    // Show the bend, with the real turn as the small "then" arrow.
                    link.send(PodProtocol.navigation(
                        icon: curve.icon, meters: meters, imperial: imperial,
                        nextIcon: g.maneuver.icon(leftHandTraffic: left, exitIcons: exits), nextMeters: g.meters - meters,
                        bottom: bottomLine(g), night: isNight))
                    return
                }
                link.send(PodProtocol.navigation(
                    icon: g.maneuver.icon(leftHandTraffic: left, exitIcons: exits), meters: g.meters, imperial: imperial,
                    nextIcon: g.next?.icon(leftHandTraffic: left, exitIcons: exits), nextMeters: g.nextMeters,
                    bottom: bottomLine(g), night: isNight, hasExit: g.maneuver.exit != nil,
                    nextEarly: defaults.bool(forKey: "nextEarly")))
            }
        }
    }

    /// The Pod's own clock appears when no screen is sent, so "clock" only needs a ping.
    private func idleScreen() {
        // In the background iOS pauses this timer, and the Pod drops the link if a compass stops updating.
        guard defaults.string(forKey: "podIdle") == "compass", nav.hasCourse,
              UIApplication.shared.applicationState != .background else { return ping() }
        let direction = CompassPoint.from(course: nav.course, previous: compass)
        if compass != direction { compass = direction }
        link.send(PodProtocol.compass(direction, night: isNight))
    }

    private func ping() {
        if compass != nil { compass = nil }
        idleTicks += 1
        if idleTicks % 3 == 0 { link.send(PodProtocol.ping) }
    }
}
