// SPDX-License-Identifier: GPL-3.0-or-later
// Counterpart of the 1 Hz loop in PodService.kt.
import Combine
import Foundation

/// Turns navigation state into Pod frames once a second. The steady stream also feeds the Pod's watchdog.
final class PodDriver: ObservableObject {
    let link = PodLink()
    let nav = Navigator()

    /// Icon code being tried from the Settings screen, if any.
    @Published var testIcon: Int?

    private var timer: Timer?
    private var idleTicks = 0
    private var splashShown = false
    private var arrivalShown = false

    private var defaults: UserDefaults { .standard }

    init() {
        defaults.register(defaults: ["voice": true, "avoidHighways": true, "twelveHour": true,
                                     "leftHandTraffic": true, "bottomLine": "arrival"])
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
        guard let p = nav.position else { return false }
        return Sun.isNight(at: p, date: Date())
    }

    func bottomLine(_ g: Guidance) -> PodProtocol.Bottom {
        if defaults.string(forKey: "bottomLine") == "remaining" {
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
            if nav.rerouting {
                link.send(PodProtocol.status(icon: PodIcon.reroute, night: isNight))
            } else if !splashShown {
                splashShown = true
                link.send(PodProtocol.status(icon: PodIcon.routeStarted, night: isNight))
            } else if let g = nav.guidance {
                let left = defaults.bool(forKey: "leftHandTraffic")
                link.send(PodProtocol.navigation(
                    icon: g.maneuver.kind.icon(leftHandTraffic: left), meters: g.meters, imperial: imperial,
                    nextIcon: g.next?.kind.icon(leftHandTraffic: left), nextMeters: g.nextMeters,
                    bottom: bottomLine(g), night: isNight, hasExit: g.maneuver.exit != nil))
            }
        }
    }

    private func ping() {
        idleTicks += 1
        if idleTicks % 3 == 0 { link.send(PodProtocol.ping) }
    }
}
