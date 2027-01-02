// SPDX-License-Identifier: GPL-3.0-or-later
import AVFoundation
import Combine
import CoreLocation
import Foundation
import MapKit

extension CLLocationCoordinate2D {
    var geo: GeoPoint { GeoPoint(lat: latitude, lon: longitude) }
}

extension GeoPoint {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

/// Finds routes, follows them with GPS (or the simulator) and speaks the turns. Runs on the main queue.
final class Navigator: NSObject, ObservableObject {
    struct Place: Identifiable {
        let id = UUID()
        let name: String
        let detail: String
        let point: GeoPoint
    }

    /// A destination used before, kept on the phone.
    struct Recent: Codable, Identifiable, Equatable {
        let name: String
        let detail: String
        let lat: Double
        let lon: Double
        var id: String { "\(name) \(lat) \(lon)" }
    }

    enum Alert { case wrongTurn, wrongWay }

    enum Phase { case idle, routing, guiding, arrived }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var results: [Place] = []
    @Published private(set) var searching = false
    @Published private(set) var destination: Place?
    @Published private(set) var route: TrackedRoute?
    @Published private(set) var guidance: Guidance?
    @Published private(set) var rerouting = false
    /// The current ride, or the last one until a new route starts.
    @Published private(set) var ride: RideStats?
    /// The trip being recorded, if any.
    @Published private(set) var recordingID: UUID?
    /// True once the bike has moved, because GPS gives no direction before that.
    @Published private(set) var hasCourse = false
    /// Called every minute while riding and once at the end, so a crash can't lose a whole ride.
    var onTrip: ((UUID, String, RideStats, [TripPoint]) -> Void)?
    @Published private(set) var alert: Alert?
    @Published private(set) var position: GeoPoint?
    @Published private(set) var course = 0.0
    @Published private(set) var speed = 0.0 // m/s
    @Published private(set) var simulating = false
    @Published private(set) var locationDenied = false
    @Published var message: String?
    @Published private(set) var recents: [Recent] = []

    private let manager = CLLocationManager()
    private let voice = AVSpeechSynthesizer()
    private var tracker: RouteTracker?
    private var simulated = 0.0
    private var spoken: Set<String> = []
    private var lastReroute = Date.distantPast
    private var routeRequest = 0
    private var offRoute = false
    private var recorder: TripRecorder?
    private var lastTripSave = Date()
    private var alertStart = Date.distantPast
    private var detouring = false

    private var defaults: UserDefaults { .standard }

    override init() {
        super.init()
        recents = defaults.data(forKey: "recents").flatMap { try? JSONDecoder().decode([Recent].self, from: $0) } ?? []
        manager.delegate = self
        voice.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
    }

    func startLocation() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
    }

    // MARK: Search

    func search(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        message = nil
        if let p = MapLink.coordinates(in: query) {
            results = [Place(name: "Shared location", detail: "\(p.lat), \(p.lon)", point: p)]
            return
        }
        searching = true
        results = []
        if let url = firstLink(in: query) {
            guard MapLink.isGoogle(url) else {
                searching = false
                message = "Only Google Maps links work here."
                return
            }
            expand(url)
            return
        }
        find(query)
    }

    private func find(_ query: String) {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let position {
            request.region = MKCoordinateRegion(center: position.coordinate,
                                                latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        }
        MKLocalSearch(request: request).start { [weak self] response, _ in
            guard let self else { return }
            self.searching = false
            self.results = (response?.mapItems ?? []).map {
                Place(name: $0.name ?? "Place", detail: $0.placemark.title ?? "",
                      point: $0.placemark.coordinate.geo)
            }
            if self.results.isEmpty { self.message = "Nothing found. Check the spelling or your connection." }
        }
    }

    private func firstLink(in text: String) -> URL? {
        text.split(whereSeparator: \.isWhitespace).first { $0.hasPrefix("https://") }.flatMap { URL(string: String($0)) }
    }

    /// Short Google Maps links only carry coordinates after their redirect.
    private func expand(_ url: URL) {
        URLSession.shared.dataTask(with: url) { [weak self] _, response, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.searching = false
                if let final = response?.url, let p = MapLink.coordinates(in: final.absoluteString) {
                    self.results = [Place(name: "Google Maps location", detail: "\(p.lat), \(p.lon)", point: p)]
                } else {
                    self.message = "That link has no coordinates. Search for the place by name instead."
                }
            }
        }.resume()
    }

    // MARK: Route

    func go(to place: Place) {
        message = nil
        guard position != nil else {
            message = "Waiting for GPS. Try again in a moment."
            return
        }
        stop()
        destination = place
        results = []
        remember(place)
        phase = .routing
        calculate()
    }

    func go(to recent: Recent) {
        go(to: Place(name: recent.name, detail: recent.detail, point: GeoPoint(lat: recent.lat, lon: recent.lon)))
    }

    private func remember(_ place: Place) {
        let new = Recent(name: place.name, detail: place.detail, lat: place.point.lat, lon: place.point.lon)
        recents = Array(([new] + recents.filter { $0 != new }).prefix(5))
        defaults.set(try? JSONEncoder().encode(recents), forKey: "recents")
    }

    func clearRecents() {
        recents = []
        defaults.removeObject(forKey: "recents")
    }

    func silence() { voice.stopSpeaking(at: .immediate) }

    private func calculate() {
        guard let from = position, let place = destination else { return }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from.coordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: place.point.coordinate))
        request.transportType = .automobile
        if defaults.bool(forKey: "avoidHighways") { request.highwayPreference = .avoid }
        if defaults.bool(forKey: "avoidTolls") { request.tollPreference = .avoid }
        routeRequest += 1
        let id = routeRequest
        MKDirections(request: request).calculate { [weak self] response, error in
            guard let self, id == self.routeRequest else { return } // cancelled or replaced
            self.rerouting = false
            guard let found = response?.routes.first,
                  let route = TrackedRoute(steps: found.steps.map(Navigator.step), duration: found.expectedTravelTime)
            else {
                self.message = "No route: \(error?.localizedDescription ?? "try another destination")"
                if self.phase == .routing { self.stop() }
                return
            }
            let corrected = self.alert == .wrongTurn
            self.message = nil
            self.offRoute = false
            self.detouring = false
            self.route = route
            self.tracker = RouteTracker(route: route)
            self.simulated = 0
            self.spoken = []
            if self.phase == .routing { self.startRide() } // not on a reroute
            self.phase = .guiding
            // Keeps GPS and the Pod link alive with the phone locked in a pocket.
            if !self.simulating { self.manager.allowsBackgroundLocationUpdates = true }
            self.follow(self.position ?? from, accuracy: 20, course: nil)
            if corrected, let g = self.guidance {
                self.say("New route. In \(self.spokenDistance(g.meters)), \(g.maneuver.instruction)")
            }
        }
    }

    private static func step(_ s: MKRoute.Step) -> RouteStep {
        let line = s.polyline
        var coords = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: line.pointCount)
        line.getCoordinates(&coords, range: NSRange(location: 0, length: line.pointCount))
        return RouteStep(instruction: s.instructions, points: coords.map(\.geo))
    }

    private func startRide() {
        ride = RideStats(start: Date())
        recorder = TripRecorder()
        recordingID = recorder?.id
        lastTripSave = Date()
    }

    private func finishRide() {
        guard recorder != nil else { return }
        ride?.finish(at: Date())
        saveTrip()
        recorder = nil
        recordingID = nil
    }

    private func saveTrip() {
        guard let ride, let recorder else { return }
        lastTripSave = Date()
        onTrip?(recorder.id, destination?.name ?? "Ride", ride, recorder.points)
    }

    func stop() {
        finishRide()
        routeRequest += 1
        phase = .idle
        route = nil
        tracker = nil
        guidance = nil
        destination = nil
        rerouting = false
        alert = nil
        offRoute = false
        detouring = false
        simulating = false
        manager.allowsBackgroundLocationUpdates = false
        voice.stopSpeaking(at: .immediate)
    }

    private func follow(_ p: GeoPoint, accuracy: Double, course: Double?) {
        guard phase == .guiding, let status = tracker?.update(p, accuracy: accuracy, course: course) else { return }
        switch status {
        case .guiding(let g):
            offRoute = false
            guidance = g
            if g.wrongWay {
                if alert != .wrongWay {
                    alert = .wrongWay
                    say("Wrong way. Turn around when it is safe and legal.")
                }
            } else {
                if alert == .wrongWay { alert = nil }
                announce(g)
            }
        case .offRoute:
            offRoute = true
            if alert != .wrongTurn {
                alert = .wrongTurn
                alertStart = Date()
                say("Wrong turn. Finding the way back.")
            }
            guard !rerouting, Date().timeIntervalSince(lastReroute) > 10 else { return }
            lastReroute = Date()
            rerouting = true
            calculate()
        case .arrived:
            say("You have arrived")
            finishRide()
            guidance = nil
            alert = nil
            simulating = false
            phase = .arrived
            manager.allowsBackgroundLocationUpdates = false
        }
    }

    // MARK: Simulator, for testing the Pod while parked

    func toggleSimulation() {
        guard phase == .guiding, let tracker else { return }
        simulating.toggle()
        simulated = tracker.progress
        detouring = false
    }

    /// Makes the simulated bike leave the route at a right angle.
    func simulateWrongTurn() {
        if simulating, alert == nil { detouring = true }
    }

    /// Called every second.
    func tick() {
        // Keep the warning up long enough to be noticed, even if the new route arrives at once.
        if alert == .wrongTurn, !offRoute, !rerouting, Date().timeIntervalSince(alertStart) > 4 { alert = nil }
        guard simulating, phase == .guiding, let route else { return }
        speed = 12.5 // 45 km/h
        if detouring, let here = position {
            let onRoute = route.point(at: simulated).bearing(to: route.point(at: simulated + 10))
            course = (onRoute + 90).truncatingRemainder(dividingBy: 360)
            let r = course * .pi / 180
            let moved = GeoPoint(lat: here.lat + speed * cos(r) / 111_320,
                                 lon: here.lon + speed * sin(r) / (111_320 * cos(here.lat * .pi / 180)))
            position = moved
            follow(moved, accuracy: 5, course: course)
            return
        }
        simulated = min(simulated + speed, route.length)
        let here = route.point(at: simulated)
        let ahead = route.point(at: simulated + 10)
        if here != ahead { course = here.bearing(to: ahead) }
        position = here
        follow(here, accuracy: 5, course: course)
    }

    // MARK: Voice

    private func announce(_ g: Guidance) {
        // Speak once early and once at the turn; the lead grows with speed.
        let lead = max(200, Int(speed * 15))
        let stage = g.meters <= max(40, Int(speed * 4)) ? "now" : g.meters <= lead ? "soon" : ""
        guard !stage.isEmpty, spoken.insert("\(Int(g.maneuver.along))\(stage)").inserted else { return }
        say(stage == "now" ? g.maneuver.instruction : "In \(spokenDistance(g.meters)), \(g.maneuver.instruction)")
    }

    private func spokenDistance(_ meters: Int) -> String {
        PodProtocol.Distance(meters: meters, imperial: defaults.bool(forKey: "imperial")).label
    }

    private func say(_ text: String) {
        guard defaults.bool(forKey: "voice") else { return }
        // Lowers music while speaking; didFinish brings it back.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers])
        voice.speak(AVSpeechUtterance(string: text))
    }
}

extension Navigator: AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard !s.isSpeaking else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

extension Navigator: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        locationDenied = m.authorizationStatus == .denied || m.authorizationStatus == .restricted
        if m.authorizationStatus == .authorizedWhenInUse || m.authorizationStatus == .authorizedAlways {
            m.startUpdatingLocation()
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard !simulating, let l = locations.last, l.horizontalAccuracy >= 0, l.horizontalAccuracy < 100 else { return }
        position = l.coordinate.geo
        speed = max(l.speed, 0)
        let moving = l.speed > 2 && l.course >= 0
        if moving {
            course = l.course
            hasCourse = true
        }
        if phase == .guiding, l.horizontalAccuracy <= 50 {
            ride?.add(l.coordinate.geo, speed: speed, at: l.timestamp)
            recorder?.add(TripPoint(time: l.timestamp, lat: l.coordinate.latitude, lon: l.coordinate.longitude,
                                    altitude: l.verticalAccuracy > 0 ? l.altitude : nil, speed: speed))
            if Date().timeIntervalSince(lastTripSave) > 60 { saveTrip() }
        }
        follow(l.coordinate.geo, accuracy: l.horizontalAccuracy, course: moving ? l.course : nil)
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}
}

#if DEBUG
extension Navigator {
    /// A fixed route that needs no GPS or network, for the layout tests.
    func startFakeRoute() {
        let a = GeoPoint(lat: 19.20, lon: 72.97), b = GeoPoint(lat: 19.204, lon: 72.97), c = GeoPoint(lat: 19.204, lon: 72.99)
        route = TrackedRoute(steps: [
            RouteStep(instruction: "At the roundabout, take the second exit onto Swami Vivekananda Long Name Road", points: [a, b]),
            RouteStep(instruction: "Arrive at the destination", points: [b, c])], duration: 900)
        tracker = route.map(RouteTracker.init)
        destination = Place(name: "Test", detail: "", point: c)
        position = a
        phase = .guiding
        follow(a, accuracy: 5, course: nil)
    }
}
#endif
