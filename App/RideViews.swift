// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct RideView: View {
    @ObservedObject var nav: Navigator
    @ObservedObject var garage: Garage
    @AppStorage("imperial") private var imperial = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    SheetHeader(title: nav.ride != nil && nav.ride?.end == nil ? "This ride" : "Last ride")
                    if let ride = nav.ride {
                        TimelineView(.periodic(from: .now, by: 1)) { context in stats(ride, at: context.date) }
                    } else {
                        Text("Start a route to record a ride.").font(.system(size: 18)).foregroundStyle(Theme.soft)
                    }
                    NavigationLink { BikesView(garage: garage) } label: { bike }
                    Text("Fuel is estimated from the bike's average economy. Simulated rides aren't counted.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.dim)
                }
                .padding(20)
            }
            .background(Theme.panel)
            .toolbar(.hidden, for: .navigationBar)
        }
        .tint(Theme.go)
    }

    private func stats(_ ride: RideStats, at now: Date) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                value(RideFormat.distance(ride.meters, imperial: imperial), size: 84, unit: 26)
                Text("Started " + ride.start.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.soft)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                cell("clock", RideFormat.time(ride.seconds(at: now)), "Riding time")
                cell("gauge.with.needle", RideFormat.speed(ride.averageSpeed(at: now), imperial: imperial), "Average speed")
                cell("flag.checkered", RideFormat.speed(ride.topSpeed, imperial: imperial), "Top speed")
                cell("drop", RideFormat.fuel(ride.litres(kmpl: garage.active.kmpl), imperial: imperial), "Fuel, estimated")
            }
        }
    }

    /// Splits "18.6 km" so the number can be large and its unit small.
    private func value(_ text: String, size: CGFloat, unit: CGFloat) -> some View {
        let parts = text.split(separator: " ", maxSplits: 1).map(String.init)
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(parts.first ?? "").font(.system(size: size, weight: .bold)).monospacedDigit()
            if parts.count > 1 {
                Text(parts[1]).font(.system(size: unit, weight: .semibold)).foregroundStyle(Theme.dim)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    private func cell(_ icon: String, _ text: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon).font(.system(size: 20, weight: .medium)).foregroundStyle(Theme.dim)
            value(text, size: 32, unit: 16)
            Text(name).font(.system(size: 16)).foregroundStyle(Theme.soft)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }

    private var bike: some View {
        HStack(spacing: 16) {
            Image(systemName: "bicycle").font(.system(size: 26)).foregroundStyle(Theme.go)
            VStack(alignment: .leading, spacing: 2) {
                Text(garage.active.name).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                Text(garage.active.model.rawValue + ", " + RideFormat.economy(garage.active.kmpl, imperial: imperial))
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.dim)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.dim)
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
    }
}

struct BikesView: View {
    @ObservedObject var garage: Garage

    var body: some View {
        Form {
            Section {
                Picker("Riding now", selection: Binding(get: { garage.activeID }, set: { garage.select($0) })) {
                    ForEach(garage.bikes) { Text($0.name).tag($0.id) }
                }
            } footer: {
                Text("Each bike remembers its own Pod. Switching bikes reconnects.")
            }
            Section("Edit") {
                ForEach(garage.bikes) { bike in
                    NavigationLink(bike.name) { BikeEditor(bike: garage.binding(for: bike)) }
                        .deleteDisabled(garage.bikes.count < 2)
                }
                .onDelete { rows in rows.map { garage.bikes[$0].id }.forEach(garage.remove) }
                Button("Add a bike") { garage.add() }
            }
        }
        .navigationTitle("Bikes")
        .toolbar(.visible, for: .navigationBar)
    }
}

struct BikeEditor: View {
    @Binding var bike: Bike

    var body: some View {
        Form {
            TextField("Name", text: $bike.name)
            Picker("Model", selection: $bike.model) {
                ForEach(BikeModel.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            if bike.model == .custom {
                HStack {
                    Text("Economy (km/L)")
                    TextField("km/L", value: $bike.customKmpl, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .navigationTitle(bike.name)
        .toolbar(.visible, for: .navigationBar)
    }
}
