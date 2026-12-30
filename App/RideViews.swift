// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct RideView: View {
    @ObservedObject var nav: Navigator
    @ObservedObject var garage: Garage
    @Environment(\.dismiss) private var dismiss
    @AppStorage("imperial") private var imperial = false

    var body: some View {
        NavigationStack {
            List {
                if let ride = nav.ride {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        VStack(spacing: 14) {
                            row("Time", RideFormat.time(ride.seconds(at: context.date)))
                            row("Distance", RideFormat.distance(ride.meters, imperial: imperial))
                            row("Average speed", RideFormat.speed(ride.averageSpeed(at: context.date), imperial: imperial))
                            row("Top speed", RideFormat.speed(ride.topSpeed, imperial: imperial))
                            row("Fuel used (estimate)",
                                RideFormat.fuel(ride.litres(kmpl: garage.active.kmpl), imperial: imperial))
                        }
                    }
                } else {
                    Text("Start a route to record a ride.").foregroundStyle(.secondary)
                }
                Section {
                    NavigationLink { BikesView(garage: garage) } label: { row("Bike", garage.active.name) }
                    row("Economy", RideFormat.economy(garage.active.kmpl, imperial: imperial))
                } footer: {
                    Text("Fuel is distance divided by the model's average economy, not a measurement. Simulated rides aren't counted.")
                }
            }
            .navigationTitle(nav.ride?.end == nil ? "This ride" : "Last ride")
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text(value).foregroundStyle(.secondary).monospacedDigit()
        }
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
    }
}
