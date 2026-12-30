// SPDX-License-Identifier: GPL-3.0-or-later
import MapKit
import SwiftUI

struct DashboardView: View {
    @ObservedObject var driver: PodDriver
    @ObservedObject var nav: Navigator
    @ObservedObject var link: PodLink
    @ObservedObject var garage: Garage

    @AppStorage("imperial") private var imperial = false
    @AppStorage("fullMap") private var fullMap = true
    @State private var camera = MapCameraPosition.automatic
    @State private var following = true
    @State private var showSearch = false
    @State private var showSettings = false
    @State private var showRide = false

    var body: some View {
        GeometryReader { geo in
            if fullMap {
                ZStack {
                    map.ignoresSafeArea()
                    overlay
                }
            } else if geo.size.width > geo.size.height {
                HStack(spacing: 0) {
                    panel.frame(width: min(320, geo.size.width * 0.38))
                    map.overlay(alignment: .bottomTrailing) { recenterButton.padding() }
                }
            } else {
                VStack(spacing: 0) {
                    map.overlay(alignment: .bottomTrailing) { recenterButton.padding() }
                    panel.frame(height: geo.size.height * 0.42)
                }
            }
        }
        .background(Color.black)
        .sheet(isPresented: $showSearch) { SearchView(nav: nav) }
        .sheet(isPresented: $showSettings) { SettingsView(driver: driver, link: link) }
        .sheet(isPresented: $showRide) { RideView(nav: nav, garage: garage) }
        .sheet(isPresented: Binding(get: { link.awaitingPin }, set: { _ in })) { PinView(link: link) }
        .onChange(of: nav.position) { recenter() }
        .onChange(of: camera.positionedByUser) { if camera.positionedByUser { following = false } }
    }

    // MARK: Map

    private var map: some View {
        Map(position: $camera) {
            if let route = nav.route {
                MapPolyline(coordinates: route.points.map(\.coordinate))
                    .stroke(.blue, lineWidth: 9)
            }
            if let place = nav.destination {
                Marker(place.name, coordinate: place.point.coordinate)
            }
            if let p = nav.position {
                Annotation("", coordinate: p.coordinate) {
                    Image(systemName: "location.north.circle.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(.white, .blue)
                        // The map turns with the bike while following, so the arrow already points up.
                        .rotationEffect(.degrees(following ? 0 : nav.course))
                }
            }
        }
        .mapStyle(.standard(showsTraffic: true))
    }

    @ViewBuilder private var recenterButton: some View {
        if !following {
            Button {
                following = true
                recenter()
            } label: {
                Image(systemName: "location.fill").font(.title2).padding(18)
            }
            .background(.thinMaterial, in: Circle())
            .accessibilityLabel("Follow my position")
        }
    }

    // MARK: Full-screen map

    private var overlay: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) { turn }
                    Spacer(minLength: 8)
                    speed(size: 34)
                }
                if let g = nav.guidance { trip(g) }
            }
            .padding(12)
            .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 18))
            .frame(maxWidth: 460)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                recenterButton
            }
            buttons
                .padding(10)
                .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 18))
                .frame(maxWidth: 460)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private func speed(size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(Int(nav.speed * (imperial ? 2.23694 : 3.6)))")
                .font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(imperial ? "mph" : "km/h").foregroundStyle(.secondary)
            Image(systemName: "dot.radiowaves.left.and.right")
                .foregroundStyle(link.state == .connected ? .green : .orange)
                .accessibilityLabel(link.state.rawValue)
        }
        .fixedSize()
    }

    private func recenter() {
        guard following, let p = nav.position else { return }
        withAnimation(.linear(duration: 1)) {
            camera = .camera(MapCamera(centerCoordinate: p.coordinate, distance: nav.speed > 16 ? 1400 : 700,
                                       heading: nav.course, pitch: nav.phase == .guiding ? 50 : 0))
        }
    }

    // MARK: Side panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            turn
            Spacer(minLength: 0)
            speed(size: 56)
            if let g = nav.guidance { trip(g) }
            buttons
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color(white: 0.09))
    }

    @ViewBuilder private var turn: some View {
        if nav.rerouting {
            Label("Finding a new route…", systemImage: "arrow.triangle.2.circlepath").font(.title3.bold())
        } else if let g = nav.guidance {
            HStack(spacing: 14) {
                Image(systemName: g.maneuver.kind.symbol)
                    .font(.system(size: 44, weight: .bold))
                    .foregroundStyle(.green)
                VStack(alignment: .leading) {
                    Text(PodProtocol.Distance(meters: g.meters, imperial: imperial).label)
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                    if let exit = g.maneuver.exit { Text("Exit \(exit)").foregroundStyle(.green) }
                }
            }
            Text(g.maneuver.instruction).font(.headline).lineLimit(2)
        } else {
            switch nav.phase {
            case .routing: ProgressView("Finding a route…")
            case .arrived: Label("You have arrived", systemImage: "flag.checkered").font(.title2.bold())
            default: Text("Where to?").font(.title2.bold())
            }
        }
        if nav.locationDenied {
            Text("Location is off. Turn it on in Settings > Privacy > Location Services.").foregroundStyle(.orange)
        }
        if let message = nav.message, !showSearch {
            Text(message).font(.footnote).foregroundStyle(.orange)
        }
    }

    private func trip(_ g: Guidance) -> some View {
        HStack {
            Label(Date().addingTimeInterval(g.remainingSeconds).formatted(date: .omitted, time: .shortened),
                  systemImage: "clock")
            Spacer()
            Text(PodProtocol.Distance(meters: g.remainingMeters, imperial: imperial).label)
        }
        .font(.headline)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            if nav.phase == .idle {
                button("magnifyingglass", "Search") { showSearch = true }
            } else {
                button("xmark", "End route") { nav.stop() }
            }
            if nav.phase == .guiding {
                button(nav.simulating ? "pause.fill" : "play.fill", "Simulate ride") { nav.toggleSimulation() }
            }
            button("speedometer", "Ride stats") { showRide = true }
            button(fullMap ? "rectangle.split.1x2" : "arrow.up.left.and.arrow.down.right",
                   fullMap ? "Show side panel" : "Full-screen map") { fullMap.toggle() }
            button("gearshape.fill", "Settings") { showSettings = true }
            Spacer(minLength: 0)
        }
    }

    private func button(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title2).frame(minWidth: 34, maxWidth: 54, minHeight: 54, maxHeight: 54)
        }
        .background(Color(white: 0.2), in: RoundedRectangle(cornerRadius: 14))
        .foregroundStyle(.white)
        .accessibilityLabel(name)
    }
}
