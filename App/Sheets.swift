// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct SearchView: View {
    @ObservedObject var nav: Navigator
    @Environment(\.dismiss) private var dismiss
    @FocusState private var typing: Bool
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetHeader(title: "Where to?")
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .bold))
                TextField("", text: $text, prompt: Text("Place, address or map link").foregroundStyle(Theme.key))
                    .accessibilityLabel("Destination")
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($typing)
                    .onSubmit { nav.search(text) }
                if !text.isEmpty {
                    Button { text = "" } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
                        .accessibilityLabel("Clear")
                }
            }
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(Theme.panel)
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .frame(height: 60)
            .background(.white, in: Capsule())
            if let message = nav.message { Text(message).font(.system(size: 16)).foregroundStyle(Theme.warn) }
            if nav.searching { ProgressView().frame(maxWidth: .infinity) }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if nav.results.isEmpty, !nav.recents.isEmpty {
                        HStack {
                            Text("Recent").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.dim)
                            Spacer()
                            Button("Clear") { nav.clearRecents() }.font(.system(size: 16)).frame(minHeight: 44)
                        }
                        ForEach(nav.recents) { place in
                            Button {
                                nav.go(to: place)
                                if nav.message == nil { dismiss() }
                            } label: { PlaceRow(icon: "clock", name: place.name, detail: place.detail) }
                        }
                    }
                    ForEach(nav.results) { place in
                        Button {
                            nav.go(to: place)
                            if nav.message == nil { dismiss() }
                        } label: { PlaceRow(icon: "mappin", name: place.name, detail: place.detail) }
                    }
                }
            }
        }
        .padding(20)
        .background(Theme.panel)
        .tint(Theme.go)
        .onAppear { typing = true }
    }
}

struct PinView: View {
    @ObservedObject var link: PodLink
    @FocusState private var typing: Bool
    @State private var pin = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                HStack {
                    Spacer()
                    RoundButton(icon: "xmark", name: "Cancel", size: 48, fill: Theme.key) { link.disconnect() }
                }
                Image(systemName: "circle.circle").font(.system(size: 72, weight: .light)).foregroundStyle(Theme.go)
                VStack(spacing: 8) {
                    Text("Enter the Pod PIN")
                        .font(.system(size: 32, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Look at the round display on your bike.").font(.system(size: 18)).foregroundStyle(Theme.soft)
                }
                .multilineTextAlignment(.center)
                boxes
                if link.pinRejected {
                    Text("The Pod rejected that PIN. Try again.").font(.system(size: 17)).foregroundStyle(Theme.warn)
                }
                Button("Pair") { link.submit(pin: pin) }
                    .buttonStyle(WideButtonStyle(fill: ready ? Theme.go : Theme.key, text: ready ? Theme.panel : Theme.soft))
                    .disabled(!ready)
                Button("The PIN has gone from my Pod") { link.confirmPairedManually() }
                    .font(.system(size: 17, weight: .semibold))
                    .frame(minHeight: 52)
            }
            .padding(20)
        }
        .background(Theme.panel)
        .tint(Theme.go)
        .interactiveDismissDisabled()
        .onAppear { typing = true }
    }

    private var ready: Bool { PodProtocol.pin(pin) != nil }

    /// Six boxes drawn over one real text field, so typing, pasting and VoiceOver work as usual.
    private var boxes: some View {
        ZStack {
            TextField("PIN", text: $pin)
                .keyboardType(.numberPad)
                .focused($typing)
                .foregroundStyle(.clear)
                .tint(.clear)
                .frame(height: 68)
                .onChange(of: pin) {
                    let digits = String(pin.filter(\.isNumber).prefix(6))
                    if digits != pin { pin = digits }
                }
            HStack(spacing: 8) {
                ForEach(0..<6, id: \.self) { i in
                    Text(i < pin.count ? String(Array(pin)[i]) : " ")
                        .font(.system(size: 32, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 68)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(i == pin.count ? Theme.go : Theme.key, lineWidth: 2)
                        }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { typing = true }
            .accessibilityHidden(true)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var driver: PodDriver
    @ObservedObject var nav: Navigator
    @ObservedObject var link: PodLink

    @AppStorage("voice") private var voice = true
    @AppStorage("avoidHighways") private var avoidHighways = true
    @AppStorage("avoidTolls") private var avoidTolls = false
    @AppStorage("bottomLine") private var bottomLine = "arrival"
    @AppStorage("cycleSeconds") private var cycleSeconds = 5
    @AppStorage("nightMode") private var nightMode = "auto"
    @AppStorage("callAlert") private var callAlert = true
    @AppStorage("curves") private var curves = true
    @AppStorage("mapColours") private var mapColours = "auto"
    @AppStorage("mapKind") private var mapKind = "road"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SheetHeader(title: "Settings").padding(20)
                Form {
                    Section { pod }.listRowBackground(link.state == .connected ? Theme.podCard : Theme.card)
                    Section("On the Pod") {
                        Picker(selection: $bottomLine) {
                            Text("Arrival").tag("arrival")
                            Text("Distance left").tag("remaining")
                            Text("Alternate").tag("cycle")
                        } label: { Label("Bottom line", systemImage: "clock") }
                        if bottomLine == "cycle" {
                            Stepper("Change every \(cycleSeconds) s", value: $cycleSeconds, in: 2...30)
                        }
                        Picker(selection: $nightMode) {
                            Text("Auto").tag("auto")
                            Text("Day").tag("day")
                            Text("Night").tag("night")
                        } label: { Label("Brightness", systemImage: "moon") }
                        Toggle(isOn: $callAlert) { Label("Incoming calls", systemImage: "phone") }
                        Toggle(isOn: $curves) { Label("Bends in the road", systemImage: "road.lanes") }
                    }
                    .listRowBackground(Theme.card)
                    Section("Route") {
                        Toggle(isOn: $voice) { Label("Voice directions", systemImage: "speaker.wave.2") }
                        Toggle(isOn: $avoidHighways) { Label("Avoid highways", systemImage: "map") }
                        Toggle(isOn: $avoidTolls) { Label("Avoid tolls", systemImage: "indianrupeesign.circle") }
                    }
                    .listRowBackground(Theme.card)
                    Section("Phone map") {
                        Picker(selection: $mapKind) {
                            Text("Road").tag("road")
                            Text("Satellite").tag("satellite")
                        } label: { Label("Style", systemImage: "square.3.layers.3d") }
                        Picker(selection: $mapColours) {
                            Text("Auto").tag("auto")
                            Text("Day").tag("day")
                            Text("Night").tag("night")
                        } label: { Label("Colours", systemImage: "circle.lefthalf.filled") }
                    }
                    .listRowBackground(Theme.card)
                    Section("More") {
                        NavigationLink { BikesView(garage: driver.garage) } label: { Label("Bikes", systemImage: "bicycle") }
                        NavigationLink { AdvancedView(driver: driver, nav: nav, link: link) } label: {
                            Label("Advanced", systemImage: "wrench.and.screwdriver")
                        }
                    }
                    .listRowBackground(Theme.card)
                    Section { credit }.listRowBackground(Color.clear)
                }
                .scrollContentBackground(.hidden)
            }
            .background(Theme.panel)
            .toolbar(.hidden, for: .navigationBar)
        }
        .tint(Theme.go)
    }

    private var pod: some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.triangle.turn.up.right.circle")
                .font(.system(size: 32))
                .foregroundStyle(link.state == .connected ? Theme.go : Theme.warn)
            VStack(alignment: .leading, spacing: 2) {
                Text("Tripper Pod").font(.system(size: 18, weight: .semibold))
                Text(link.state.rawValue).font(.system(size: 15)).foregroundStyle(Theme.soft)
            }
            Spacer(minLength: 0)
            Button(link.state == .idle ? "Connect" : "Disconnect") {
                if link.state == .idle { link.connect() } else { link.disconnect() }
            }
            .buttonStyle(.plain)
            .font(.system(size: 16, weight: .semibold))
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(link.state == .connected ? Theme.podKey : Theme.key, in: Capsule())
        }
        .padding(.vertical, 6)
    }

    private var credit: some View {
        VStack(spacing: 6) {
            (Text("Made with ") + Text(Image(systemName: "heart.fill")).foregroundStyle(Theme.love)
                + Text(" by Aditya Deshmukh"))
                .font(.system(size: 16, weight: .semibold))
                .accessibilityLabel("Made with love by Aditya Deshmukh")
            Text("Version \(version). Based on Cruizer by neo.").font(.system(size: 14)).foregroundStyle(Theme.dim)
        }
        .frame(maxWidth: .infinity)
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}

/// Rarely needed options and the tools for testing while parked.
struct AdvancedView: View {
    @ObservedObject var driver: PodDriver
    @ObservedObject var nav: Navigator
    @ObservedObject var link: PodLink

    @AppStorage("imperial") private var imperial = false
    @AppStorage("twelveHour") private var twelveHour = true
    @AppStorage("leftHandTraffic") private var leftHandTraffic = true
    @AppStorage("exitIcons") private var exitIcons = false
    @AppStorage("nextEarly") private var nextEarly = false

    var body: some View {
        Form {
            Section {
                Button(nav.simulating ? "Pause simulated ride" : "Simulate this ride") { nav.toggleSimulation() }
                    .disabled(nav.phase != .guiding)
                Button("Test a wrong turn") { nav.simulateWrongTurn() }.disabled(!nav.simulating)
                Toggle("Send a test icon", isOn: Binding(
                    get: { driver.testIcon != nil }, set: { driver.testIcon = $0 ? 0 : nil }))
                if let icon = driver.testIcon {
                    Stepper("Icon 0x" + String(format: "%02X", icon),
                            value: Binding(get: { icon }, set: { driver.testIcon = $0 }), in: 0...0x45)
                }
            } header: {
                Text("Test while parked")
            } footer: {
                Text("Start a route first, then simulate it.")
            }
            .listRowBackground(Theme.card)
            Section("Units and traffic") {
                Toggle("12-hour clock", isOn: $twelveHour).onChange(of: twelveHour) { driver.sendClock() }
                Toggle("Drive on the left", isOn: $leftHandTraffic)
                Toggle("Miles", isOn: $imperial)
            }
            .listRowBackground(Theme.card)
            Section {
                Toggle("Roundabout exit icons", isOn: $exitIcons)
                Toggle("Show the following turn earlier", isOn: $nextEarly)
            } header: {
                Text("Experimental")
            } footer: {
                Text("Check icons 0x32 to 0x3A with the test icon first. They may be drawn for driving on the right.")
            }
            .listRowBackground(Theme.card)
            Section("Pod messages") {
                if link.log.isEmpty { Text("Nothing yet").foregroundStyle(Theme.dim) }
                ForEach(Array(link.log.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption.monospaced())
                }
            }
            .listRowBackground(Theme.card)
            Section { Button("Forget this Pod", role: .destructive) { link.forget() } }.listRowBackground(Theme.card)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.panel)
        .navigationTitle("Advanced")
        .toolbar(.visible, for: .navigationBar)
        .onDisappear { driver.testIcon = nil }
    }
}
