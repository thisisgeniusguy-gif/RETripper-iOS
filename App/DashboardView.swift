// SPDX-License-Identifier: GPL-3.0-or-later
import MapKit
import SwiftUI

struct DashboardView: View {
    @ObservedObject var driver: PodDriver
    @ObservedObject var nav: Navigator
    @ObservedObject var link: PodLink
    @ObservedObject var trips: TripStore

    enum Sheet: String, Identifiable {
        case search, settings, trips, pin
        var id: String { rawValue }
    }

    @AppStorage("imperial") private var imperial = false
    @AppStorage("voice") private var voice = true
    @AppStorage("mapColours") private var mapColours = "auto"
    @AppStorage("mapKind") private var mapKind = "road"
    @State private var camera = MapCameraPosition.automatic
    @State private var following = true
    @State private var sheet: Sheet?
    @State private var m = Metrics()

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            ZStack {
                // The padding keeps the rider and Apple's map credit clear of the panels.
                map
                    .safeAreaPadding(wide ? EdgeInsets(top: 60, leading: panelWidth(geo.size) + 18, bottom: 76, trailing: 0)
                                          : EdgeInsets(top: nav.phase == .idle ? 0 : m.f(m.compact ? 150 : 220), leading: 0,
                                                       bottom: m.f(nav.phase == .idle ? (m.compact ? 250 : 370) : 130), trailing: 0))
                    .ignoresSafeArea()
                if wide { landscape(panelWidth(geo.size)) } else { portrait }
            }
            .onChange(of: geo.size, initial: true) { m = Metrics(geo.size) }
        }
        .background(Theme.panel)
        .sheet(item: $sheet, onDismiss: showPinIfNeeded) { item in
            switch item {
            case .search: SearchView(nav: nav)
            case .settings: SettingsView(driver: driver, garage: driver.garage, nav: nav, link: link)
            case .trips: TripsView(nav: nav, store: trips)
            case .pin: PinView(link: link)
            }
        }
        .onChange(of: nav.position) { recenter() }
        .onChange(of: camera.positionedByUser) { if camera.positionedByUser { following = false } }
        .onChange(of: link.awaitingPin) {
            if link.awaitingPin { sheet = .pin } else if sheet == .pin { sheet = nil }
        }
        #if DEBUG
        .onAppear { sheet = UserDefaults.standard.string(forKey: "screen").flatMap(Sheet.init(rawValue:)) }
        #endif
    }

    private func panelWidth(_ size: CGSize) -> CGFloat { min(m.f(292), size.width * 0.42) }

    /// Another sheet may have been open when the Pod asked for its PIN.
    private func showPinIfNeeded() {
        if link.awaitingPin { sheet = .pin }
    }

    // MARK: Map

    private var map: some View {
        Map(position: $camera) {
            if let route = nav.route {
                MapPolyline(coordinates: route.points.map(\.coordinate))
                    .stroke(Theme.go.opacity(nav.alert == .wrongTurn ? 0.5 : 1), lineWidth: 11)
            }
            if let place = nav.destination {
                Marker(place.name, coordinate: place.point.coordinate)
            }
            if let p = nav.position {
                Annotation("", coordinate: p.coordinate) {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: m.f(26)))
                        .foregroundStyle(Theme.go)
                        .frame(width: 56, height: 56)
                        .background(Theme.panel, in: Circle())
                        .overlay { Circle().stroke(.white, lineWidth: 4) }
                        // The map turns with the bike while following, so the arrow already points up.
                        .rotationEffect(.degrees(following ? 0 : nav.course))
                        .accessibilityLabel("Your position")
                }
            }
        }
        .mapStyle(mapKind == "satellite" ? .hybrid(elevation: .realistic, showsTraffic: true)
                                         : .standard(elevation: .realistic, showsTraffic: true))
        .environment(\.colorScheme, darkMap ? .dark : .light)
    }

    private var darkMap: Bool {
        mapColours == "auto" ? driver.sunIsDown : mapColours == "night"
    }

    private func recenter() {
        guard following, let p = nav.position else { return }
        // Zoom in for the junction, out at speed.
        let near = (nav.guidance?.meters ?? .max) < 150
        withAnimation(.linear(duration: 1)) {
            camera = .camera(MapCamera(centerCoordinate: p.coordinate,
                                       distance: near ? 420 : nav.speed > 16 ? 1400 : 700,
                                       heading: nav.course, pitch: nav.phase == .guiding ? 50 : 0))
        }
    }

    // MARK: Layouts

    private var portrait: some View {
        VStack(spacing: 0) {
            Group {
                if nav.phase == .idle { homeBar } else { turnCard }
            }
            .padding(.horizontal, 12)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                mapButtons(wide: false)
            }
            .padding(12)
            Group {
                if nav.phase == .idle { home } else { trip }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)
                    .fill(Theme.panel)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .padding(.top, 8)
    }

    private func landscape(_ width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Group {
                if nav.phase == .idle {
                    ScrollView { home.padding(18) }
                        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 28))
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        turnCard
                        Spacer(minLength: 0)
                        HStack(alignment: .bottom) {
                            speed
                            Spacer()
                            podButton
                        }
                        .padding(20)
                    }
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: 28))
                }
            }
            .frame(width: width)
            Spacer(minLength: 12)
            VStack(alignment: .trailing) {
                if nav.phase == .idle { homeBar.frame(maxWidth: 340) }
                mapButtons(wide: true)
                Spacer(minLength: 0)
                if nav.phase != .idle {
                    HStack(spacing: 18) {
                        arrival
                        endButton(height: 46)
                    }
                    .padding(.leading, 24)
                    .padding(7)
                    .background(Theme.panel, in: Capsule())
                }
            }
        }
        .padding(.vertical, 12)
    }

    // MARK: Home

    private var homeBar: some View {
        HStack(spacing: 10) {
            Button { sheet = .settings } label: {
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(podStatus)
                        if let compass = driver.compass {
                            Text("Showing compass, \(compass.label)")
                                .font(.system(size: m.f(14)))
                                .foregroundStyle(Theme.soft)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                } icon: {
                    Image(systemName: driver.compass == nil ? podIcon : "location.north.circle").foregroundStyle(podColour)
                }
                .font(.system(size: m.f(17), weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(height: 56)
                .background(Theme.panel, in: Capsule())
            }
            Spacer(minLength: 0)
            RoundButton(icon: "slider.horizontal.3", name: "Settings", size: 56) { sheet = .settings }
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Where to?")
                .font(.system(size: m.f(30), weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Button { sheet = .search } label: {
                Label { Text("Search or paste a map link") } icon: { Image(systemName: "magnifyingglass").foregroundStyle(Theme.podKey) }
                    .font(.system(size: m.f(18), weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(Theme.panel)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                    .background(.white, in: Capsule())
            }
            ForEach(nav.recents.prefix(m.compact ? 1 : 2)) { place in
                Button { nav.go(to: place) } label: { PlaceRow(icon: "clock", name: place.name, detail: place.detail) }
            }
            Button { sheet = .trips } label: { tripsCard }
                .accessibilityLabel("Trips")
            notices
        }
    }

    private var tripsCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "road.lanes").font(.system(size: m.f(24), weight: .medium)).foregroundStyle(Theme.go)
            VStack(alignment: .leading, spacing: 2) {
                Text("Trips").font(.system(size: m.f(18), weight: .semibold)).foregroundStyle(.white)
                Text(trips.latest.map { "Last ride " + RideFormat.distance($0.meters, imperial: imperial) + ", "
                        + $0.start.formatted(.dateTime.day().month()) } ?? "Your rides appear here")
                    .font(.system(size: m.f(15)))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.go)
        }
        .padding(.horizontal, 18)
        .frame(minHeight: m.f(68))
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
    }

    // MARK: Riding

    @ViewBuilder private var turnCard: some View {
        if nav.alert == .wrongTurn {
            warning("exclamationmark.triangle", "Wrong turn", "Finding the way back")
        } else if nav.alert == .wrongWay {
            warning("arrow.uturn.down", "Wrong way", "Turn around when it is safe and legal")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    if let g = nav.guidance, !nav.rerouting {
                        HStack(spacing: 16) {
                            turnIcon(g.maneuver)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(PodProtocol.Distance(meters: g.meters, imperial: imperial).label)
                                    .font(.system(size: m.f(48), weight: .bold))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                if let exit = g.maneuver.exit {
                                    Text("Take exit \(exit)")
                                        .font(.system(size: m.f(20), weight: .semibold))
                                        .foregroundStyle(Theme.go)
                                }
                                Text(ManeuverParser.shortText(g.maneuver.instruction))
                                    .font(.system(size: m.f(21), weight: .medium))
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.8)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    } else {
                        IconLabel(nav.phase == .arrived ? "You have arrived" : "Finding a route",
                                  nav.phase == .arrived ? "flag.checkered" : "arrow.triangle.2.circlepath")
                            .font(.system(size: m.f(26), weight: .bold))
                    }
                    notices
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                if let g = nav.guidance, !nav.rerouting, let next = g.next, let meters = g.nextMeters {
                    IconLabel(thenText(next, meters), next.kind.symbol)
                        .font(.system(size: m.f(16), weight: .medium))
                        .foregroundStyle(Theme.soft)
                        .lineLimit(1)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.card)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 28))
        }
    }

    @ViewBuilder private func turnIcon(_ maneuver: Maneuver) -> some View {
        if let exit = maneuver.exit {
            ZStack {
                ExitArrow().stroke(Theme.go, style: StrokeStyle(lineWidth: m.f(5), lineCap: .round, lineJoin: .round))
                Text("\(exit)").font(.system(size: m.f(20), weight: .bold)).offset(y: m.f(8))
            }
            .frame(width: m.f(60), height: m.f(66))
        } else {
            Image(systemName: maneuver.kind.symbol)
                .font(.system(size: m.f(46), weight: .bold))
                .foregroundStyle(Theme.go)
                .frame(width: m.f(60))
        }
    }

    private func thenText(_ next: Maneuver, _ meters: Int) -> String {
        let distance = PodProtocol.Distance(meters: meters, imperial: imperial).label
        return next.kind == .destination ? "Then arrive in \(distance)"
                                         : "Then \(ManeuverParser.shortText(next.instruction)) in \(distance)"
    }

    private func warning(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon).font(.system(size: m.f(44), weight: .bold)).frame(width: m.f(60))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: m.f(34), weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(detail).font(.system(size: m.f(19), weight: .medium))
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.warnText)
        .padding(20)
        .background(Theme.warn, in: RoundedRectangle(cornerRadius: 28))
        .accessibilityElement(children: .combine)
    }

    private var trip: some View {
        VStack(spacing: 14) {
            HStack(alignment: .bottom) {
                speed
                Spacer()
                endButton(height: m.button)
            }
            HStack {
                arrival
                Spacer(minLength: 8)
                podButton
            }
        }
    }

    private var speed: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(Int(nav.speed * (imperial ? 2.23694 : 3.6)))")
                .font(.system(size: m.f(60), weight: .bold))
                .monospacedDigit()
            Text(imperial ? "mph" : "km/h")
                .font(.system(size: m.f(17), weight: .medium))
                .foregroundStyle(Theme.dim)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var arrival: some View {
        if let g = nav.guidance, nav.alert != .wrongTurn, !nav.rerouting {
            HStack(spacing: 18) {
                Text("Arrive " + Date().addingTimeInterval(g.remainingSeconds)
                    .formatted(date: .omitted, time: .shortened))
                Text(PodProtocol.Distance(meters: g.remainingMeters, imperial: imperial).label + " left")
            }
            .font(.system(size: m.f(17), weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        } else if nav.phase != .arrived {
            Text("Updating arrival time").font(.system(size: m.f(17), weight: .medium)).foregroundStyle(Theme.soft)
        }
    }

    private func endButton(height: CGFloat) -> some View {
        Button { nav.stop() } label: {
            Text(nav.phase == .arrived ? "Done" : "End")
                .font(.system(size: m.f(18), weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 26)
                .frame(height: height)
                .background(Theme.key, in: Capsule())
        }
        .accessibilityLabel(nav.phase == .arrived ? "Done" : "End route")
    }

    // MARK: Shared

    /// Upright: one column. Sideways: two columns, because there is less height.
    @ViewBuilder private func mapButtons(wide: Bool) -> some View {
        if nav.phase == .idle {
            centreButton
        } else if wide || m.compact {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 12) { menuButtons }
                VStack(spacing: 12) { rideButtons }
            }
        } else {
            VStack(spacing: 12) {
                menuButtons
                rideButtons
            }
        }
    }

    /// Always visible while riding, so the menus never disappear.
    @ViewBuilder private var menuButtons: some View {
        RoundButton(icon: "slider.horizontal.3", name: "Settings", size: m.button) { sheet = .settings }
        RoundButton(icon: "road.lanes", name: "Trips", size: m.button) { sheet = .trips }
    }

    @ViewBuilder private var rideButtons: some View {
        RoundButton(icon: voice ? "speaker.wave.2.fill" : "speaker.slash.fill",
                    name: voice ? "Mute voice" : "Turn voice on", size: m.button) {
            voice.toggle()
            if !voice { nav.silence() }
        }
        centreButton
    }

    private var centreButton: some View {
        RoundButton(icon: following ? "location.fill" : "location", name: "Centre map on me", size: m.button) {
            following = true
            recenter()
        }
    }

    /// Small Pod status while riding. Opens Settings.
    private var podButton: some View {
        Button { sheet = .settings } label: {
            Label("Pod", systemImage: podIcon)
                .font(.system(size: m.f(17), weight: .medium))
                .foregroundStyle(podColour)
                .frame(minHeight: 44)
        }
        .accessibilityLabel("\(podStatus). Open settings")
    }

    private var podStatus: String { link.state == .connected ? "Pod connected" : link.state.rawValue }
    private var podIcon: String { link.state == .connected ? "checkmark.circle" : "exclamationmark.circle" }
    private var podColour: Color { link.state == .connected ? Theme.go : Theme.warn }

    @ViewBuilder private var notices: some View {
        if nav.locationDenied {
            Text("Location is off. Turn it on in Settings > Privacy & Security > Location Services.")
                .font(.system(size: m.f(16))).foregroundStyle(Theme.warn)
        }
        if let message = nav.message, sheet != .search {
            Text(message).font(.system(size: m.f(16))).foregroundStyle(Theme.warn)
        }
    }
}

/// A roundabout seen from above, with the way out at the top. The exit number goes in the middle.
struct ExitArrow: Shape {
    func path(in rect: CGRect) -> Path {
        let u = rect.height / 76, x = rect.midX
        func p(_ dx: Double, _ y: Double) -> CGPoint { CGPoint(x: x + dx * u, y: rect.minY + y * u) }
        var path = Path()
        path.move(to: p(0, 73))
        path.addLine(to: p(0, 66))
        path.addEllipse(in: CGRect(x: x - 19 * u, y: rect.minY + 28 * u, width: 38 * u, height: 38 * u))
        path.move(to: p(0, 28))
        path.addLine(to: p(0, 5))
        path.move(to: p(-11, 15))
        path.addLine(to: p(0, 4))
        path.addLine(to: p(11, 15))
        return path
    }
}

struct PlaceRow: View {
    let icon: String
    let name: String
    let detail: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Theme.go)
                .frame(width: 44, height: 44)
                .background(Theme.key, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                if !detail.isEmpty { Text(detail).font(.system(size: 15)).foregroundStyle(Theme.dim) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}
