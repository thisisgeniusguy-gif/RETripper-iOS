// SPDX-License-Identifier: GPL-3.0-or-later
import MapKit
import SwiftUI

struct TripsView: View {
    @ObservedObject var nav: Navigator
    @ObservedObject var store: TripStore
    @AppStorage("imperial") private var imperial = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SheetHeader(title: "Trips")
                    if let ride = nav.ride, ride.end == nil { current(ride) }
                    if shown.isEmpty {
                        Text("Your rides appear here after you follow a route. Simulated rides aren't saved.")
                            .font(.system(size: 18))
                            .foregroundStyle(Theme.soft)
                    } else {
                        HStack(alignment: .firstTextBaseline) {
                            BigValue(text: RideFormat.distance(shown.reduce(0) { $0 + $1.meters }, imperial: imperial),
                                     size: 60, unit: 22)
                            Spacer()
                            Text(shown.count == 1 ? "1 ride" : "\(shown.count) rides in all")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(Theme.soft)
                        }
                        ForEach(TripMonth.group(shown)) { month in
                            HStack(alignment: .firstTextBaseline) {
                                Text(month.id.formatted(.dateTime.month(.wide).year())).font(.system(size: 19, weight: .semibold))
                                Spacer()
                                Text(RideFormat.distance(month.meters, imperial: imperial))
                                    .font(.system(size: 15))
                                    .foregroundStyle(Theme.soft)
                            }
                            .padding(.top, 6)
                            ForEach(month.trips) { trip in
                                NavigationLink { TripView(trip: trip, store: store) } label: { row(trip) }
                            }
                        }
                    }
                    Label("Saved only on this iPhone", systemImage: "lock")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.soft)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)
                }
                .padding(20)
            }
            .background(Theme.panel)
            .toolbar(.hidden, for: .navigationBar)
        }
        .tint(Theme.go)
    }

    /// The ride in progress is saved every minute, but shown in its own card until it ends.
    private var shown: [Trip] { store.trips.filter { $0.id != nav.recordingID } }

    private func current(_ ride: RideStats) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("This ride").font(.system(size: 18, weight: .semibold))
                    Text("Top speed " + RideFormat.speed(ride.topSpeed, imperial: imperial))
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.soft)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(RideFormat.distance(ride.meters, imperial: imperial)).font(.system(size: 18, weight: .bold))
                    Text(RideFormat.time(ride.seconds(at: context.date))).font(.system(size: 15)).monospacedDigit()
                }
            }
            .padding(18)
            .background(Theme.podCard, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    private func row(_ trip: Trip) -> some View {
        HStack(spacing: 14) {
            Sketch(points: trip.sketch)
                .stroke(Theme.go, lineWidth: 3)
                .padding(11)
                .frame(width: 60, height: 60)
                .background(Theme.key, in: RoundedRectangle(cornerRadius: 16))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(trip.name).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                Text(trip.start.formatted(.dateTime.weekday().day().month().hour().minute()))
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.dim)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text(RideFormat.distance(trip.meters, imperial: imperial))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Text(RideFormat.short(trip.seconds)).font(.system(size: 15)).foregroundStyle(Theme.soft)
            }
            .fixedSize()
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }
}

/// The ride's outline, without a map.
struct Sketch: Shape {
    let points: [[Double]]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (i, p) in points.enumerated() where p.count == 2 {
            let q = CGPoint(x: rect.minX + rect.width * p[0], y: rect.minY + rect.height * p[1])
            if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
        }
        return path
    }
}

/// Splits "18.6 km" so the number can be large and its unit small.
struct BigValue: View {
    let text: String
    let size: CGFloat
    let unit: CGFloat

    var body: some View {
        let parts = text.split(separator: " ", maxSplits: 1).map(String.init)
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(parts.first ?? "").font(.system(size: size, weight: .bold)).monospacedDigit()
            if parts.count > 1 {
                Text(parts[1]).font(.system(size: unit, weight: .semibold)).foregroundStyle(Theme.dim)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

struct TripView: View {
    let trip: Trip
    let store: TripStore
    @AppStorage("imperial") private var imperial = false
    @Environment(\.dismiss) private var dismiss
    @State private var points: [TripPoint] = []
    @State private var confirmDelete = false
    @State private var exporting = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    RoundButton(icon: "chevron.left", name: "Back to trips", size: 48, fill: Theme.key) { dismiss() }
                    Spacer()
                    RoundButton(icon: "trash", name: "Delete trip", size: 48, fill: Theme.key) { confirmDelete = true }
                }
                Group {
                    if points.count > 1 { TripMap(points: points) } else { Theme.card }
                }
                .frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 24))
                VStack(alignment: .leading, spacing: 4) {
                    Text(trip.name).font(.system(size: 30, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text(trip.start.formatted(date: .abbreviated, time: .shortened) + " to "
                        + trip.end.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.soft)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    cell(RideFormat.distance(trip.meters, imperial: imperial), "Distance")
                    cell(RideFormat.short(trip.seconds), "Riding time")
                    cell(RideFormat.speed(trip.averageSpeed, imperial: imperial), "Average speed")
                    cell(RideFormat.speed(trip.topSpeed, imperial: imperial), "Top speed")
                }
                Label("\(trip.bikeName), about \(RideFormat.fuel(trip.litres, imperial: imperial)) of fuel", systemImage: "fuelpump")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.soft)
                NavigationLink { ReplayView(name: trip.name, points: points) } label: {
                    Label("Replay ride", systemImage: "play.fill")
                }
                .buttonStyle(WideButtonStyle())
                .disabled(Replay(points: points) == nil)
                Button { exporting = true } label: { Label("Export GPX", systemImage: "square.and.arrow.up") }
                    .buttonStyle(WideButtonStyle(fill: Theme.key, text: .white))
                    .disabled(points.count < 2)
            }
            .padding(20)
        }
        .background(Theme.panel)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { if points.isEmpty { points = store.points(for: trip.id) } }
        .sheet(isPresented: $exporting) { ExportView(trip: trip, points: points) }
        .confirmationDialog("Delete this trip?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete trip", role: .destructive) {
                store.delete(trip.id)
                dismiss()
            }
        } message: {
            Text("It can't be recovered.")
        }
    }

    private func cell(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            BigValue(text: value, size: 28, unit: 15)
            Text(name).font(.system(size: 15)).foregroundStyle(Theme.soft)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

/// Keeps drawing quick on long rides.
private func thinned(_ points: [TripPoint], to count: Int = 500) -> [TripPoint] {
    guard points.count > count, let last = points.last else { return points }
    let step = Double(points.count) / Double(count)
    return (0..<count).map { points[Int(Double($0) * step)] } + [last]
}

struct TripMap: View {
    let points: [TripPoint]

    var body: some View {
        Map(initialPosition: .region(region), interactionModes: []) {
            MapPolyline(coordinates: thinned(points).map(\.geo.coordinate)).stroke(Theme.go, lineWidth: 6)
            Annotation("", coordinate: points[0].geo.coordinate) { dot(.white) }
            Annotation("", coordinate: points[points.count - 1].geo.coordinate) { dot(Theme.go) }
        }
        .accessibilityLabel("Map of the ride")
    }

    private func dot(_ colour: Color) -> some View {
        Circle().fill(colour).frame(width: 16, height: 16).overlay { Circle().stroke(Theme.panel, lineWidth: 3) }
    }

    private var region: MKCoordinateRegion {
        let lats = points.map(\.lat), lons = points.map(\.lon)
        let low = GeoPoint(lat: lats.min()!, lon: lons.min()!), high = GeoPoint(lat: lats.max()!, lon: lons.max()!)
        let size = low.offset(to: high)
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: (low.lat + high.lat) / 2, longitude: (low.lon + high.lon) / 2),
                                  latitudinalMeters: max(size.y * 1.35, 400), longitudinalMeters: max(size.x * 1.35, 400))
    }
}

struct ReplayView: View {
    let name: String
    private let replay: Replay?
    private let line: [TripPoint]
    private let speeds: [Double]
    private static let rates = [1.0, 5, 20, 60]

    @AppStorage("imperial") private var imperial = false
    @Environment(\.dismiss) private var dismiss
    @State private var seconds = 0.0
    @State private var playing = true
    @State private var rate = 20.0
    @State private var camera = MapCameraPosition.automatic

    init(name: String, points: [TripPoint]) {
        self.name = name
        replay = Replay(points: points)
        line = thinned(points)
        speeds = replay?.speeds(count: 120) ?? []
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            if let replay {
                let now = replay.moment(at: seconds)
                if wide {
                    HStack(spacing: 0) {
                        map(now)
                        ScrollView { controls(replay, now) }.frame(width: min(340, geo.size.width * 0.48))
                    }
                } else {
                    VStack(spacing: 0) {
                        map(now)
                        controls(replay, now)
                    }
                }
            }
        }
        .background(Theme.panel)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: playing) {
            guard playing, let replay else { return }
            while !Task.isCancelled, seconds < replay.duration {
                try? await Task.sleep(for: .milliseconds(100))
                seconds = min(seconds + rate / 10, replay.duration)
            }
            if seconds >= replay.duration { playing = false }
        }
        .onChange(of: seconds, initial: true) {
            guard let replay else { return }
            camera = .camera(MapCamera(centerCoordinate: replay.moment(at: seconds).point.coordinate, distance: 2200))
        }
    }

    private func map(_ now: Replay.Moment) -> some View {
        Map(position: $camera, interactionModes: []) {
            MapPolyline(coordinates: line.map(\.geo.coordinate)).stroke(Theme.dim, lineWidth: 5)
            MapPolyline(coordinates: line.filter { $0.time <= now.time }.map(\.geo.coordinate) + [now.point.coordinate])
                .stroke(Theme.go, lineWidth: 7)
            Annotation("", coordinate: now.point.coordinate) {
                Image(systemName: "location.north.fill")
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Theme.panel, in: Circle())
                    .overlay { Circle().stroke(.white, lineWidth: 3) }
                    .rotationEffect(.degrees(now.course))
            }
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: 12) {
                RoundButton(icon: "chevron.left", name: "Back to trip", size: 52) { dismiss() }
                Text(name)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 20)
                    .frame(height: 52)
                    .background(Theme.panel, in: Capsule())
            }
            .padding(12)
        }
    }

    private func controls(_ replay: Replay, _ now: Replay.Moment) -> some View {
        VStack(spacing: 14) {
            HStack(alignment: .bottom) {
                BigValue(text: RideFormat.speed(now.speed, imperial: imperial), size: 52, unit: 17)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(now.time.formatted(date: .omitted, time: .shortened)).font(.system(size: 19, weight: .semibold))
                    Text(RideFormat.distance(now.meters, imperial: imperial) + " of " + RideFormat.distance(replay.meters, imperial: imperial))
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.soft)
                }
                .fixedSize()
            }
            ZStack(alignment: .leading) {
                SpeedLine(speeds: speeds).stroke(Theme.dim.opacity(0.6), lineWidth: 2.5)
                SpeedLine(speeds: speeds).stroke(Theme.go, lineWidth: 3)
                    .mask(alignment: .leading) {
                        Rectangle().scaleEffect(x: max(0.001, seconds / replay.duration), anchor: .leading)
                    }
            }
            .frame(height: 64)
            .accessibilityHidden(true)
            Slider(value: $seconds, in: 0...replay.duration)
                .frame(minHeight: 44)
                .accessibilityLabel("Position in the ride")
            HStack {
                pill("Start") { seconds = 0 }
                Spacer()
                Button {
                    if seconds >= replay.duration { seconds = 0 }
                    playing.toggle()
                } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(Theme.panel)
                        .frame(width: 68, height: 68)
                        .background(Theme.go, in: Circle())
                }
                .accessibilityLabel(playing ? "Pause" : "Play")
                Spacer()
                pill("\(Int(rate))x") {
                    let i = Self.rates.firstIndex(of: rate) ?? 0
                    rate = Self.rates[(i + 1) % Self.rates.count]
                }
                .accessibilityLabel("Replay speed, \(Int(rate)) times")
            }
        }
        .padding(20)
        .background(Theme.panel)
    }

    private func pill(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 88, height: 50)
                .background(Theme.key, in: Capsule())
        }
    }
}

struct SpeedLine: Shape {
    let speeds: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let top = max(speeds.max() ?? 1, 1)
        for (i, s) in speeds.enumerated() {
            let q = CGPoint(x: rect.minX + rect.width * Double(i) / Double(max(speeds.count - 1, 1)),
                            y: rect.maxY - rect.height * s / top)
            if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
        }
        return path
    }
}

struct ExportView: View {
    let trip: Trip
    let points: [TripPoint]
    @AppStorage("hideEnds") private var hideEnds = true
    @State private var file: URL?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SheetHeader(title: "Export GPX")
                HStack(spacing: 14) {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.system(size: 24))
                        .foregroundStyle(Theme.go)
                        .frame(width: 56, height: 56)
                        .background(Theme.podCard, in: RoundedRectangle(cornerRadius: 16))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(GPX.fileName(trip.name, date: trip.start)).font(.system(size: 17, weight: .semibold))
                        Text("Route, times and height").font(.system(size: 15)).foregroundStyle(Theme.dim)
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
                Toggle(isOn: $hideEnds) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Hide start and end").font(.system(size: 17, weight: .semibold))
                        Text("Leaves out the first and last 200 m, so your home isn't shown.")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.soft)
                    }
                }
                .padding(16)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
                Text("Works with Strava, Garmin Connect and other apps that open GPX files.")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.soft)
                if let file {
                    ShareLink(item: file) { Label("Share file", systemImage: "square.and.arrow.up") }
                        .buttonStyle(WideButtonStyle())
                } else {
                    Text("This ride is too short to hide both ends.").font(.system(size: 16)).foregroundStyle(Theme.warn)
                }
            }
            .padding(20)
        }
        .background(Theme.panel)
        .tint(Theme.go)
        .onChange(of: hideEnds, initial: true) { file = write() }
    }

    private func write() -> URL? {
        let kept = hideEnds ? GPX.hidingEnds(points, meters: 200) : points
        guard kept.count > 1 else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(GPX.fileName(trip.name, date: trip.start))
        do {
            try Data(GPX.file(name: trip.name, points: kept).utf8).write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
