import XCTest
@testable import PodCore

final class PodCoreTests: XCTestCase {
    // MARK: Protocol (same vectors as the Android tests)

    func testHardwareConfirmedCRCs() {
        XCTAssertEqual(Array(PodProtocol.pairNew.suffix(2)), [0x50, 0xA7])
        XCTAssertEqual(Array(PodProtocol.resume.suffix(2)), [0x40, 0x45])
        XCTAssertEqual(Array(PodProtocol.ping.suffix(2)), [0x45, 0xD9])
    }

    func testPin() {
        XCTAssertEqual(Array(PodProtocol.pin("123456")!.prefix(8)), [0x20, 49, 50, 51, 52, 53, 54, 0])
        XCTAssertNil(PodProtocol.pin("12345"))
        XCTAssertNil(PodProtocol.pin("12a456"))
        XCTAssertNil(PodProtocol.pin("१२३४५६"))
        XCTAssertEqual(PodProtocol.pinReply([0x20, 1]), true)
        XCTAssertEqual(PodProtocol.pinReply([0x20, 0]), false)
        XCTAssertNil(PodProtocol.pinReply([0x03, 1]))
    }

    func testSetTime() {
        XCTAssertEqual(Array(PodProtocol.setTime(hour: 14, minute: 37, twelveHour: false).prefix(3)), [0x50, 14, 37])
        XCTAssertEqual(PodProtocol.setTime(hour: 16, minute: 5, twelveHour: true)[1], 0x84)
        XCTAssertEqual(PodProtocol.setTime(hour: 0, minute: 30, twelveHour: true)[1], 0x4C)
    }

    func testNavigationFrame() {
        let f = PodProtocol.navigation(icon: PodIcon.right, meters: 55, imperial: false, nextIcon: PodIcon.straight,
                                       nextMeters: 220, bottom: .remaining(meters: 15200, imperial: false), night: true)
        XCTAssertEqual(Array(f.prefix(18)),
                       [0x10, 0x11, 0x15, 0, 60, 1, 0x21, 0x09, 0, 250, 0x11, 0, 152, 2, 0, 0, 0, 0])
        XCTAssertEqual(f.count, 20)
    }

    func testNextTurnHiddenWhenFar() {
        let f = PodProtocol.navigation(icon: PodIcon.straight, meters: 900, imperial: false, nextIcon: 9,
                                       nextMeters: 100, bottom: .blank, night: false)
        XCTAssertEqual(Array(f[7...9]), [0xFF, 0xFF, 0xFF])
        XCTAssertEqual(Array(f[11...13]), [0xFF, 0xFF, 0xFF])
    }

    func testDistances() {
        XCTAssertEqual(PodProtocol.Distance(meters: 85, imperial: false).label, "90 m")
        XCTAssertEqual(PodProtocol.Distance(meters: 1200, imperial: false).label, "1.2 km")
        XCTAssertEqual(PodProtocol.Distance(meters: 16093, imperial: true).value, 100)
    }

    func testCallFrame() {
        XCTAssertEqual(Array(PodProtocol.call.prefix(3)), [0x40, 0x05, 0])
        XCTAssertEqual(PodProtocol.call.count, 20)
    }

    func testNextTurnEarly() {
        func next(_ meters: Int, early: Bool) -> UInt8 {
            PodProtocol.navigation(icon: PodIcon.left, meters: meters, imperial: false, nextIcon: PodIcon.right,
                                   nextMeters: 80, bottom: .blank, night: false, nextEarly: early)[7]
        }
        XCTAssertEqual(next(300, early: false), 0xFF)
        XCTAssertEqual(next(300, early: true), 0x15)
        XCTAssertEqual(next(900, early: true), 0xFF)
        XCTAssertEqual(next(90, early: false), 0x15)
    }

    func testRoundaboutExitIcons() {
        func icon(_ kind: TurnKind, _ exit: Int?, _ on: Bool) -> Int {
            Maneuver(kind: kind, exit: exit, instruction: "", along: 0).icon(leftHandTraffic: true, exitIcons: on)
        }
        XCTAssertEqual(icon(.roundabout, 1, true), 0x0B)
        XCTAssertEqual(icon(.roundabout, 9, true), 0x13)
        XCTAssertEqual(icon(.roundabout, 10, true), 0x0A)
        XCTAssertEqual(icon(.roundabout, nil, true), 0x0A)
        XCTAssertEqual(icon(.roundabout, 2, false), 0x0A)
        XCTAssertEqual(icon(.left, 2, true), 0x14)
    }

    func testAlternatingBottomLine() {
        let shown = [0, 4, 5, 9, 10].map {
            PodProtocol.Bottom.showsArrival(at: Date(timeIntervalSince1970: $0), every: 5)
        }
        XCTAssertEqual(shown, [true, true, false, false, true])
        _ = PodProtocol.Bottom.showsArrival(at: Date(), every: 0) // must not divide by zero
    }

    // MARK: Ride

    func testRideStats() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var ride = RideStats(start: t0)
        // About 11.1 m north every second for 100 s.
        for i in 0...100 {
            ride.add(GeoPoint(lat: 19.2 + Double(i) * 0.0001, lon: 72.97), speed: 11.1, at: t0 + Double(i))
        }
        XCTAssertEqual(ride.meters, 1113, accuracy: 2)
        ride.add(GeoPoint(lat: 19.21001, lon: 72.97), speed: 0, at: t0 + 101) // drift while parked
        ride.add(GeoPoint(lat: 19.5, lon: 72.97), speed: 11, at: t0 + 102) // GPS jump
        XCTAssertEqual(ride.meters, 1113, accuracy: 2)
        XCTAssertEqual(ride.topSpeed, 11.1)
        ride.finish(at: t0 + 200)
        ride.add(GeoPoint(lat: 19.5001, lon: 72.97), speed: 30, at: t0 + 201)
        XCTAssertEqual(ride.topSpeed, 11.1)
        XCTAssertEqual(ride.seconds(at: t0 + 999), 200)
        XCTAssertEqual(ride.averageSpeed(at: t0 + 999), 5.57, accuracy: 0.02)
        XCTAssertEqual(ride.litres(kmpl: 36.5), 0.0305, accuracy: 0.0002)
        XCTAssertEqual(RideFormat.time(3725), "1:02:05")
        XCTAssertEqual(RideFormat.speed(10, imperial: false), "36 km/h")
    }

    func testBikes() throws {
        var bike = Bike(name: "Red", model: .classic350, podID: UUID())
        XCTAssertEqual(bike.kmpl, 37.7)
        XCTAssertEqual(try JSONDecoder().decode(Bike.self, from: JSONEncoder().encode(bike)), bike)
        bike.model = .custom
        bike.customKmpl = 0
        XCTAssertEqual(bike.kmpl, 1)
    }

    // MARK: Instructions

    func testInstructions() {
        XCTAssertEqual(ManeuverParser.parse("Turn right onto Left Bank Road")?.kind, .right)
        XCTAssertEqual(ManeuverParser.parse("Turn left onto Wright Street")?.kind, .left)
        XCTAssertEqual(ManeuverParser.parse("Slight left onto NH 48")?.kind, .slightLeft)
        XCTAssertEqual(ManeuverParser.parse("Keep right")?.kind, .keepRight)
        XCTAssertEqual(ManeuverParser.parse("Make a U-turn")?.kind, .uTurn)
        XCTAssertEqual(ManeuverParser.parse("The destination is on your right")?.kind, .destination)
        XCTAssertNil(ManeuverParser.parse("बाएँ मुड़ें"))
        let r = ManeuverParser.parse("At the roundabout, take the second exit onto MG Road")
        XCTAssertEqual(r?.kind, .roundabout)
        XCTAssertEqual(r?.exit, 2)
        XCTAssertEqual(TurnKind.roundabout.icon(leftHandTraffic: true), 0x0A)
        XCTAssertEqual(TurnKind.uTurn.icon(leftHandTraffic: true), 0x1A)
    }

    // MARK: Tracking. North ~1113 m, right turn east ~1050 m, left turn north ~1113 m.

    let a = GeoPoint(lat: 19.20, lon: 72.97), b = GeoPoint(lat: 19.21, lon: 72.97)
    let c = GeoPoint(lat: 19.21, lon: 72.98), d = GeoPoint(lat: 19.22, lon: 72.98)

    func check(_ route: TrackedRoute, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(route.maneuvers.map(\.kind), [.right, .left, .destination], file: file, line: line)
        XCTAssertEqual(route.maneuvers[0].along, 1113, accuracy: 3, file: file, line: line)
        XCTAssertEqual(route.maneuvers[1].along, 2164, accuracy: 5, file: file, line: line)
    }

    func testInstructionAtStepEnd() {
        check(TrackedRoute(steps: [
            RouteStep(instruction: "", points: [a]),
            RouteStep(instruction: "Turn right onto X", points: [a, b]),
            RouteStep(instruction: "Turn left onto Y", points: [b, c]),
            RouteStep(instruction: "Arrive at the destination", points: [c, d])], duration: 300)!)
    }

    func testInstructionAtStepStart() {
        check(TrackedRoute(steps: [
            RouteStep(instruction: "Head north", points: [a, b]),
            RouteStep(instruction: "Turn right onto X", points: [b, c]),
            RouteStep(instruction: "Turn left onto Y", points: [c, d]),
            RouteStep(instruction: "Arrive at the destination", points: [d])], duration: 300)!)
    }

    func testNonEnglishUsesGeometry() {
        check(TrackedRoute(steps: [
            RouteStep(instruction: "", points: [a]),
            RouteStep(instruction: "दाएँ मुड़ें", points: [a, b]),
            RouteStep(instruction: "बाएँ मुड़ें", points: [b, c]),
            RouteStep(instruction: "मंज़िल", points: [c, d])], duration: 300)!)
    }

    func makeTracker() -> RouteTracker {
        RouteTracker(route: TrackedRoute(steps: [
            RouteStep(instruction: "Turn right onto X", points: [a, b]),
            RouteStep(instruction: "Turn left onto Y", points: [b, c]),
            RouteStep(instruction: "Arrive at the destination", points: [c, d])], duration: 300)!)
    }

    func testFullRide() {
        var t = makeTracker()
        var seen: [TurnKind] = []
        var arrived = false
        var last = Int.max
        for m in stride(from: 0.0, through: t.route.length, by: 10) {
            switch t.update(t.route.point(at: m), accuracy: 5) {
            case .guiding(let g):
                if seen.last != g.maneuver.kind { seen.append(g.maneuver.kind) }
                XCTAssertLessThanOrEqual(g.remainingMeters, last)
                last = g.remainingMeters
            case .arrived: arrived = true
            case .offRoute: XCTFail("off route at \(m)")
            }
        }
        XCTAssertEqual(seen, [.right, .left, .destination])
        XCTAssertTrue(arrived)
    }

    func testUTurnOnSameRoad() {
        let mid = GeoPoint(lat: 19.205, lon: 72.97)
        var t = RouteTracker(route: TrackedRoute(steps: [
            RouteStep(instruction: "Make a U-turn", points: [a, b]),
            RouteStep(instruction: "Arrive at the destination", points: [b, mid])], duration: 200)!)
        var arrivedAt: Double?
        for m in stride(from: 0.0, through: t.route.length, by: 10) {
            if case .arrived = t.update(t.route.point(at: m), accuracy: 5, course: m < 1113 ? 0 : 180), arrivedAt == nil {
                arrivedAt = m
            }
        }
        XCTAssertEqual(arrivedAt ?? 0, t.route.length - 25, accuracy: 12)
    }

    func testCurveIsFoundButJunctionIsNot() {
        // A bend 1113 m in with no instruction, then an instructed left at the next corner.
        var t = RouteTracker(route: TrackedRoute(steps: [
            RouteStep(instruction: "Turn left onto Y", points: [a, b, c]),
            RouteStep(instruction: "Arrive at the destination", points: [c, d])], duration: 300)!)
        var curves: [Curve] = []
        for m in stride(from: 0.0, through: t.route.length, by: 10) {
            guard case .guiding(let g) = t.update(t.route.point(at: m), accuracy: 5) else { continue }
            if let c = g.curve {
                XCTAssertGreaterThanOrEqual(g.curveMeters!, 0)
                XCTAssertLessThanOrEqual(g.curveMeters!, 200)
                if curves.last != c { curves.append(c) }
            }
        }
        XCTAssertFalse(curves.isEmpty)
        for c in curves {
            XCTAssertEqual(c.along, 1113, accuracy: 25)
            XCTAssertGreaterThan(c.angle, 0)
        }
    }

    func testMissedTurnIsCaughtQuickly() {
        var t = makeTracker()
        for m in stride(from: 900.0, through: 1113, by: 12.5) { _ = t.update(t.route.point(at: m), accuracy: 5, course: 0) }
        // Rides straight on instead of turning right.
        var caughtAt: Double?
        for m in stride(from: 12.5, through: 200, by: 12.5) where caughtAt == nil {
            let p = GeoPoint(lat: 19.21 + m / 111_320, lon: 72.97)
            if case .offRoute = t.update(p, accuracy: 5, course: 0) { caughtAt = m }
        }
        XCTAssertLessThanOrEqual(caughtAt ?? 999, 60)
    }

    func testRidingBackwardsIsWrongWay() {
        var t = makeTracker()
        var flags: [Bool] = []
        for m in stride(from: 800.0, through: 700, by: -12.5) {
            if case .guiding(let g) = t.update(t.route.point(at: m), accuracy: 5, course: 180) { flags.append(g.wrongWay) }
        }
        XCTAssertEqual(Array(flags.prefix(3)), [false, false, true])
        XCTAssertEqual(flags.last, true)
        if case .guiding(let g) = t.update(t.route.point(at: 710), accuracy: 5, course: 0) { XCTAssertFalse(g.wrongWay) }
    }

    func testCorrectRideNeverWarns() {
        var t = makeTracker()
        for m in stride(from: 0.0, through: t.route.length - 30, by: 12.5) {
            let p = t.route.point(at: m)
            // 12 m of sideways GPS error.
            let noisy = GeoPoint(lat: p.lat + 8 / 111_320, lon: p.lon + 9 / 105_000)
            let course = p.bearing(to: t.route.point(at: m + 8))
            guard case .guiding(let g) = t.update(noisy, accuracy: 10, course: course) else { return XCTFail("off route at \(m)") }
            XCTAssertFalse(g.wrongWay)
        }
    }

    func testShortText() {
        XCTAssertEqual(ManeuverParser.shortText("Turn left onto MG Road"), "MG Road")
        XCTAssertEqual(ManeuverParser.shortText("Keep right toward Panaji"), "Panaji")
        XCTAssertEqual(ManeuverParser.shortText("Make a U-turn"), "Make a U-turn")
        XCTAssertEqual(ManeuverParser.shortText("बाएँ मुड़ें"), "बाएँ मुड़ें")
    }

    func testStraightRoadHasNoCurves() {
        let r = TrackedRoute(steps: [RouteStep(instruction: "Go", points: [a, b])], duration: 60)!
        XCTAssertNil(r.curve(from: 0, to: r.length))
    }

    func testOffRouteNeedsSeveralFixes() {
        var t = makeTracker()
        _ = t.update(a, accuracy: 5)
        let away = GeoPoint(lat: 19.205, lon: 72.96)
        for i in 1...4 {
            let s = t.update(away, accuracy: 5)
            if case .offRoute = s { XCTAssertEqual(i, 4) } else { XCTAssertLessThan(i, 4) }
        }
    }

    func testDegenerateRoute() {
        XCTAssertNil(TrackedRoute(steps: [RouteStep(instruction: "", points: [a, a])], duration: 1))
        XCTAssertNil(TrackedRoute(steps: [], duration: 1))
    }

    // MARK: Helpers

    func testNight() {
        let thane = GeoPoint(lat: 19.2183, lon: 72.9781)
        let iso = ISO8601DateFormatter()
        // Sunset in Thane on 30 Dec is a little after 18:00 IST.
        XCTAssertFalse(Sun.isNight(at: thane, date: iso.date(from: "2026-12-30T17:45:00+05:30")!))
        XCTAssertTrue(Sun.isNight(at: thane, date: iso.date(from: "2026-12-30T18:30:00+05:30")!))
        XCTAssertTrue(Sun.isNight(at: thane, date: iso.date(from: "2026-12-30T06:45:00+05:30")!))
        XCTAssertFalse(Sun.isNight(at: thane, date: iso.date(from: "2026-12-30T07:30:00+05:30")!))
    }

    func testMapLinks() {
        let p = GeoPoint(lat: 15.4909, lon: 73.8278)
        XCTAssertEqual(MapLink.coordinates(in: "15.4909, 73.8278"), p)
        XCTAssertEqual(MapLink.coordinates(in: "https://www.google.com/maps/place/X/@15.1,73.1,17z/data=!3d15.4909!4d73.8278"), p)
        XCTAssertEqual(MapLink.coordinates(in: "https://www.google.com/maps?q=15.4909,73.8278"), p)
        XCTAssertNil(MapLink.coordinates(in: "Panjim, Goa"))
        XCTAssertTrue(MapLink.isGoogle(URL(string: "https://maps.app.goo.gl/abc")!))
        XCTAssertFalse(MapLink.isGoogle(URL(string: "https://google.com.evil.in/maps")!))
    }

    // MARK: Trips

    /// 1 km north at 10 m/s, one fix a second.
    func makePoints() -> [TripPoint] {
        (0...100).map { i in
            TripPoint(time: Date(timeIntervalSince1970: 1_798_800_000 + Double(i)), lat: 19.2 + Double(i) * 10 / 111_320,
                      lon: 72.97, altitude: 12, speed: i == 50 ? 20 : 10)
        }
    }

    func testCompassMatchesRealPackets() {
        // Captured from a Pod by wazetripper.
        XCTAssertEqual(PodProtocol.compass(.se, night: true).suffix(6), [0x70, 0, 0, 0, 0xCE, 0xD1])
        XCTAssertEqual(PodProtocol.compass(.n, night: true).suffix(6), [0x10, 0, 0, 0, 0x97, 0x03])
        XCTAssertEqual(PodProtocol.compass(.n, night: false).suffix(2), [0x94, 0x76])
    }

    func testCompassDirections() {
        XCTAssertEqual(CompassPoint.from(course: 141, previous: nil), .se)
        XCTAssertEqual(CompassPoint.from(course: 350, previous: nil), .n)
        XCTAssertEqual(CompassPoint.from(course: 30, previous: .n), .n)
        XCTAssertEqual(CompassPoint.from(course: 30, previous: nil), .ne)
        XCTAssertEqual(CompassPoint.from(course: 335, previous: .n), .n)
        XCTAssertEqual(CompassPoint.from(course: 90, previous: .n), .e)
    }

    func testExitIconsFollowTrafficSide() {
        XCTAssertEqual(PodIcon.roundaboutExit(1, leftHandTraffic: true), 0x0B)
        XCTAssertEqual(PodIcon.roundaboutExit(9, leftHandTraffic: true), 0x13)
        XCTAssertEqual(PodIcon.roundaboutExit(1, leftHandTraffic: false), 0x32)
        XCTAssertNil(PodIcon.roundaboutExit(10, leftHandTraffic: true))
    }

    func testRecorderSkipsNoise() {
        var r = TripRecorder()
        for p in makePoints() { r.add(p) }
        let moving = r.points.count
        XCTAssertGreaterThan(moving, 90)
        var still = r.points.last!
        for _ in 0..<30 { still.time += 1; r.add(still) }
        XCTAssertEqual(r.points.count, moving + 3)
        r.add(TripPoint(time: still.time + 1, lat: 20, lon: 72.97, altitude: nil, speed: 10)) // jump
        XCTAssertEqual(r.points.count, moving + 3)
    }

    func testReplay() {
        let r = Replay(points: makePoints())!
        XCTAssertEqual(r.duration, 100)
        XCTAssertEqual(r.meters, 1000, accuracy: 2)
        let m = r.moment(at: 25.5)
        XCTAssertEqual(m.meters, 255, accuracy: 1)
        XCTAssertEqual(m.course, 0, accuracy: 0.1)
        XCTAssertEqual(r.moment(at: 50).speed, 20, accuracy: 0.01)
        XCTAssertEqual(r.moment(at: -5).meters, 0)
        XCTAssertEqual(r.moment(at: 999).meters, r.meters)
        XCTAssertEqual(r.speeds(count: 11)[5], 20, accuracy: 0.01)
        XCTAssertNil(Replay(points: []))
    }

    func testGPXHidesEnds() {
        let kept = GPX.hidingEnds(makePoints(), meters: 200)
        XCTAssertGreaterThan(kept.first!.geo.distance(to: makePoints().first!.geo), 200)
        XCTAssertGreaterThan(kept.last!.geo.distance(to: makePoints().last!.geo), 200)
        XCTAssertEqual(kept.count, 59, accuracy: 2)
        XCTAssertTrue(GPX.hidingEnds(Array(makePoints().prefix(20)), meters: 200).isEmpty)
    }

    func testGPXFile() {
        let text = GPX.file(name: "A & B <x>", points: makePoints())
        XCTAssertTrue(text.contains("<name>A &amp; B &lt;x&gt;</name>"))
        XCTAssertEqual(text.components(separatedBy: "<trkpt ").count - 1, 101)
        XCTAssertTrue(text.contains("lat=\"19.200000\" lon=\"72.970000\"><ele>12.0</ele><time>2027-01-01T"))
        XCTAssertNotNil(text.data(using: .utf8))
        XCTAssertEqual(GPX.fileName("Fort/Aguada: 1", date: makePoints()[0].time, timeZone: TimeZone(identifier: "Asia/Kolkata")!),
                       "Fort Aguada 1 2027-01-01.gpx")
        XCTAssertTrue(GPX.fileName("///", date: Date()).hasPrefix("Ride "))
    }

    func testMonthsAndSketch() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        func trip(_ iso: String, _ m: Double) -> Trip {
            let d = ISO8601DateFormatter().date(from: iso)!
            return Trip(id: UUID(), name: "T", start: d, end: d + 60, meters: m, topSpeed: 1, bikeName: "B", kmpl: 36,
                        sketch: Trip.sketch(of: makePoints()))
        }
        let all = [trip("2026-12-27T10:00:00Z", 24300), trip("2027-01-01T10:00:00Z", 18600), trip("2026-12-30T10:00:00Z", 11200)]
        let months = TripMonth.group(all, calendar: utc)
        XCTAssertEqual(months.map(\.trips.count), [1, 2])
        XCTAssertEqual(months[1].meters, 35500)
        XCTAssertEqual(months[1].trips[0].meters, 11200)
        XCTAssertEqual(all[0].sketch.count, 24)
        XCTAssertTrue(all[0].sketch.allSatisfy { (0...1).contains($0[0]) && (0...1).contains($0[1]) })
        XCTAssertEqual(all[0].sketch.first![1], 1, accuracy: 0.001) // starts at the bottom, rides north
        XCTAssertEqual(try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(all[0])), all[0])
    }
}
