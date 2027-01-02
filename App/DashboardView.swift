// SPDX-License-Identifier: GPL-3.0-or-later
import MapKit
import SwiftUI

struct DashboardView: View {
    @ObservedObject var driver: PodDriver
    @ObservedObject var nav: Navigator
    @ObservedObject var link: PodLink
    @ObservedObject var garage: Garage

    enum Sheet: String, Identifiable {
        case search, settings, ride, pin
        var id: String { rawValue }
    }

    @AppStorage("imperial") private var imperial = false
    @AppStorage("voice") private var voice = true
    @AppStorage("mapColours") private var mapColours = "auto"
    @AppStorage("mapKind") private var mapKind = "road"
    @State private var camera = MapCameraPosition.automatic
    @State private var following = true
    @State private var sheet: Sheet?

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            ZStack {
                // The padding keeps the rider and Apple's map credit clear of the panels.
                map
                    .safeAreaPadding(wide ? EdgeInsets(top: 60, leading: 310, bottom: 76, trailing: 0)
                                          : EdgeInsets(top: nav.phase == .idle ? 0 : 220, leading: 0,
                                                       bottom: nav.phase == .idle ? 290 : 130, trailing: 0))
                    .ignoresSafeArea()
                if wide { landscape } else { portrait }
            }
        }
        .background(Theme.panel)
        .sheet(item: $sheet, onDismiss: showPinIfNeeded) { item in
            switch item {
            case .search: SearchView(nav: nav)
            case .settings: SettingsView(driver: driver, nav: nav, link: link)
            case .ride: RideView(nav: nav, garage: garage)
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
                        .font(.system(size: 26))
                        .foregroundStyle(.white)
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

    private var landscape: some View {
        HStack(alignment: .top, spacing: 0) {
            Group {
                if nav.phase == .idle {
                    home
                        .padding(20)
                        .frame(maxHeight: .infinity, alignment: .top)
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
            .frame(width: 292)
            Spacer(minLength: 12)
            VStack(alignment: .trailing) {
                if nav.phase == .idle { homeBar.frame(maxWidth: 320) }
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
                    Text(podStatus).lineLimit(1).minimumScaleFactor(0.8)
                } icon: {
                    Image(systemName: podIcon).foregroundStyle(podColour)
                }
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(height: 52)
                .background(Theme.panel, in: Capsule())
            }
            Spacer(minLength: 0)
            RoundButton(icon: "chart.bar.fill", name: "Ride stats", size: 52) { sheet = .ride }
            RoundButton(icon: "slider.horizontal.3", name: "Settings", size: 52) { sheet = .settings }
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Where to?")
                .font(.system(size: 30, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Button { sheet = .search } label: {
                Label("Search or paste a map link", systemImage: "magnifyingglass")
                    .font(.system(size: 18, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(Theme.panel)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                    .background(.white, in: Capsule())
            }
            ForEach(nav.recents.prefix(2)) { place in
                Button { nav.go(to: place) } label: { PlaceRow(icon: "clock", name: place.name, detail: place.detail) }
            }
            notices
        }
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
                            Image(systemName: g.maneuver.kind.symbol)
                                .font(.system(size: 46, weight: .bold))
                                .foregroundStyle(Theme.go)
                                .frame(width: 60)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(PodProtocol.Distance(meters: g.meters, imperial: imperial).label)
                                    .font(.system(size: 48, weight: .bold))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                Text(roadText(g.maneuver))
                                    .font(.system(size: 21, weight: .medium))
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.8)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    } else {
                        Label(nav.phase == .arrived ? "You have arrived" : "Finding a route",
                              systemImage: nav.phase == .arrived ? "flag.checkered" : "arrow.triangle.2.circlepath")
                            .font(.system(size: 26, weight: .bold))
                    }
                    notices
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                if let g = nav.guidance, !nav.rerouting, let next = g.next, let meters = g.nextMeters {
                    Label(thenText(next, meters), systemImage: next.kind.symbol)
                        .font(.system(size: 16, weight: .medium))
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

    private func roadText(_ m: Maneuver) -> String {
        let road = ManeuverParser.shortText(m.instruction)
        return m.exit.map { "Exit \($0), \(road)" } ?? road
    }

    private func thenText(_ next: Maneuver, _ meters: Int) -> String {
        let distance = PodProtocol.Distance(meters: meters, imperial: imperial).label
        return next.kind == .destination ? "Then arrive in \(distance)"
                                         : "Then \(ManeuverParser.shortText(next.instruction)) in \(distance)"
    }

    private func warning(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon).font(.system(size: 44, weight: .bold)).frame(width: 60)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 34, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(detail).font(.system(size: 19, weight: .medium))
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
                endButton(height: 60)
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
                .font(.system(size: 60, weight: .bold))
                .monospacedDigit()
            Text(imperial ? "mph" : "km/h")
                .font(.system(size: 17, weight: .medium))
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
            .font(.system(size: 17, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        } else if nav.phase != .arrived {
            Text("Updating arrival time").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.soft)
        }
    }

    private func endButton(height: CGFloat) -> some View {
        Button { nav.stop() } label: {
            Text(nav.phase == .arrived ? "Done" : "End")
                .font(.system(size: 18, weight: .semibold))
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
        } else if wide {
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
        RoundButton(icon: "slider.horizontal.3", name: "Settings") { sheet = .settings }
        RoundButton(icon: "chart.bar.fill", name: "Ride stats") { sheet = .ride }
    }

    @ViewBuilder private var rideButtons: some View {
        RoundButton(icon: voice ? "speaker.wave.2.fill" : "speaker.slash.fill",
                    name: voice ? "Mute voice" : "Turn voice on") {
            voice.toggle()
            if !voice { nav.silence() }
        }
        centreButton
    }

    private var centreButton: some View {
        RoundButton(icon: following ? "location.fill" : "location", name: "Centre map on me") {
            following = true
            recenter()
        }
    }

    /// Small Pod status while riding. Opens Settings.
    private var podButton: some View {
        Button { sheet = .settings } label: {
            Label("Pod", systemImage: podIcon)
                .font(.system(size: 17, weight: .medium))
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
                .font(.system(size: 16)).foregroundStyle(Theme.warn)
        }
        if let message = nav.message, sheet != .search {
            Text(message).font(.system(size: 16)).foregroundStyle(Theme.warn)
        }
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
                .foregroundStyle(Theme.soft)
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
