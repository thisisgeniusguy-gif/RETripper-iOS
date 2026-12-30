// SPDX-License-Identifier: GPL-3.0-or-later
// Counterpart of the 1 Hz loop in PodService.kt.
import Combine
import Foundation

/// Turns navigation state into Pod frames once a second. The steady stream also feeds the Pod's watchdog.
final class PodDriver: ObservableObject {
    let link = PodLink()
    let nav = Navigator()
    let garage: Garage
    private let calls = CallWatcher()

    /// Icon code being tried from the Settings screen, if any.
    @Published var testIcon: Int?

    private var timer: Timer?
    private var idleTicks = 0
    private var splashShown = false
    private var arrivalShown = false

    private var defaults: UserDefaults { .standard }

    init() {
        garage = Garage(pairedPod: link.savedID)
        defaults.register(defaults: ["voice": true, "avoidHighways": true, "twelveHour": true,
                                     "leftHandTraffic": true, "bottomLine": "arrival", "cycleSeconds": 5,
                                     "nightMode": "auto", "callAlert": true, "curves": true])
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
        guard link.state == .connected else { return }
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
            arrivalShown = false
            ping()
        case .routing:
            link.send(PodProtocol.status(icon: PodIcon.routeStarted, night: isNight))
        case .arrived:
            splashShown = false
            guard !arrivalShown else { return ping() }
            arrivalShown = true
            link.send(PodProtocol.navigation(icon: PodIcon.destination, meters: 0, imperial: imperial, nextIcon: nil,
                                             nextMeters: nil, bottom: .blank, night: isNight))
        case .guiding:
            arrivalShown = false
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

    private func ping() {
        idleTicks += 1
        if idleTicks % 3 == 0 { link.send(PodProtocol.ping) }
    }
}
