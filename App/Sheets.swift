// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct SearchView: View {
    @ObservedObject var nav: Navigator
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Place, address or Google Maps link", text: $text)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit { nav.search(text) }
                    Button("Search") { nav.search(text) }
                }
                if nav.searching { ProgressView() }
                if let message = nav.message { Text(message).foregroundStyle(.orange) }
                ForEach(nav.results) { place in
                    Button {
                        nav.go(to: place)
                        if nav.message == nil { dismiss() }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(place.name).font(.headline)
                            Text(place.detail).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Where to?")
            .toolbar { Button("Close") { dismiss() } }
        }
    }
}

struct PinView: View {
    @ObservedObject var link: PodLink
    @State private var pin = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Enter the 6-digit PIN shown on the Tripper Pod") {
                    TextField("PIN", text: $pin).keyboardType(.numberPad)
                    Button("Pair") { link.submit(pin: pin) }.disabled(PodProtocol.pin(pin) == nil)
                    if link.pinRejected { Text("The Pod rejected that PIN. Try again.").foregroundStyle(.red) }
                }
                Section("If the PIN disappeared from the Pod but this screen stayed") {
                    Button("The Pod accepted it") { link.confirmPairedManually() }
                }
                Button("Cancel", role: .cancel) { link.disconnect() }
            }
            .navigationTitle("Pair the Pod")
        }
        .interactiveDismissDisabled()
    }
}

struct SettingsView: View {
    @ObservedObject var driver: PodDriver
    @ObservedObject var link: PodLink
    @Environment(\.dismiss) private var dismiss

    @AppStorage("voice") private var voice = true
    @AppStorage("avoidHighways") private var avoidHighways = true
    @AppStorage("avoidTolls") private var avoidTolls = false
    @AppStorage("imperial") private var imperial = false
    @AppStorage("twelveHour") private var twelveHour = true
    @AppStorage("leftHandTraffic") private var leftHandTraffic = true
    @AppStorage("bottomLine") private var bottomLine = "arrival"
    @AppStorage("cycleSeconds") private var cycleSeconds = 5
    @AppStorage("nightMode") private var nightMode = "auto"
    @AppStorage("callAlert") private var callAlert = true
    @AppStorage("exitIcons") private var exitIcons = false
    @AppStorage("nextEarly") private var nextEarly = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Tripper Pod") {
                    Text(link.state.rawValue)
                    if link.state == .idle {
                        Button("Connect") { link.connect() }
                    } else {
                        Button("Disconnect") { link.disconnect() }
                    }
                    Button("Forget this Pod", role: .destructive) { link.forget() }
                    Picker("Bottom line", selection: $bottomLine) {
                        Text("Arrival time").tag("arrival")
                        Text("Distance left").tag("remaining")
                        Text("Alternate").tag("cycle")
                    }
                    if bottomLine == "cycle" {
                        Stepper("Change every \(cycleSeconds) s", value: $cycleSeconds, in: 2...30)
                    }
                    Picker("Pod screen", selection: $nightMode) {
                        Text("Day and night").tag("auto")
                        Text("Always day").tag("day")
                        Text("Always night").tag("night")
                    }
                    Toggle("Show incoming calls", isOn: $callAlert)
                    Toggle("12-hour clock", isOn: $twelveHour)
                        .onChange(of: twelveHour) { driver.sendClock() }
                }
                Section("Route") {
                    Toggle("Voice directions", isOn: $voice)
                    Toggle("Avoid highways", isOn: $avoidHighways)
                    Toggle("Avoid tolls", isOn: $avoidTolls)
                    Toggle("Drive on the left", isOn: $leftHandTraffic)
                    Toggle("Miles", isOn: $imperial)
                }
                Section {
                    Toggle("Roundabout exit icons", isOn: $exitIcons)
                    Toggle("Show the following turn earlier", isOn: $nextEarly)
                } header: {
                    Text("Experimental")
                } footer: {
                    Text("Check icons 0x32 to 0x3A in the icon tester first. They may be drawn for driving on the right.")
                }
                Section("Bikes") {
                    NavigationLink(driver.garage.active.name) { BikesView(garage: driver.garage) }
                }
                Section("Icon tester (parked only)") {
                    Toggle("Send a test icon", isOn: Binding(
                        get: { driver.testIcon != nil }, set: { driver.testIcon = $0 ? 0 : nil }))
                    if let icon = driver.testIcon {
                        Stepper("Icon 0x" + String(format: "%02X", icon),
                                value: Binding(get: { icon }, set: { driver.testIcon = $0 }), in: 0...0x45)
                    }
                }
                Section("Pod messages") {
                    if link.log.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
                    ForEach(Array(link.log.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption.monospaced())
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
            .onDisappear { driver.testIcon = nil }
        }
    }
}
