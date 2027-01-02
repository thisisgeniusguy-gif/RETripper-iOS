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
                Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.podKey)
                TextField("", text: $text, prompt: Text("Place, address or map link").foregroundStyle(Theme.key))
                    .accessibilityLabel("Destination")
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($typing)
                    .onSubmit { nav.search(text) }
                if !text.isEmpty {
                    Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.podKey).frame(width: 44, height: 44) }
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
    @ObservedObject var garage: Garage
    @ObservedObject var nav: Navigator
    @ObservedObject var link: PodLink

    @AppStorage("voice") private var voice = true
    @AppStorage("avoidHighways") private var avoidHighways = true
    @AppStorage("avoidTolls") private var avoidTolls = false
    @AppStorage("mapColours") private var mapColours = "auto"
    @AppStorage("mapKind") private var mapKind = "road"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SheetHeader(title: "Settings").padding(20)
                Form {
                    Section { pod }.listRowBackground(link.state == .connected ? Theme.podCard : Theme.card)
                    Section {
                        NavigationLink { PodDisplayView() } label: { IconLabel("Pod display", "circle.circle") }
                        NavigationLink { BikesView(garage: garage) } label: {
                            HStack {
                                IconLabel("Bikes", "bicycle")
                                Spacer()
                                Text(garage.active.name).foregroundStyle(Theme.dim).lineLimit(1)
                            }
                        }
                    }
                    .listRowBackground(Theme.card)
                    Section("Route") {
                        Toggle(isOn: $voice) { IconLabel("Voice directions", "speaker.wave.2") }
                        Toggle(isOn: $avoidHighways) { IconLabel("Avoid highways", "map") }
                        Toggle(isOn: $avoidTolls) { IconLabel("Avoid tolls", "indianrupeesign.circle") }
                    }
                    .listRowBackground(Theme.card)
                    Section("Phone map") {
                        Picker(selection: $mapKind) {
                            Text("Road").tag("road")
                            Text("Satellite").tag("satellite")
                        } label: { IconLabel("Style", "square.3.layers.3d") }
                        Picker(selection: $mapColours) {
                            Text("Auto").tag("auto")
                            Text("Day").tag("day")
                            Text("Night").tag("night")
                        } label: { IconLabel("Colours", "circle.lefthalf.filled") }
                    }
                    .listRowBackground(Theme.card)
                    Section("More") {
                        NavigationLink { AdvancedView(driver: driver, nav: nav, link: link) } label: {
                            IconLabel("Advanced", "wrench.and.screwdriver")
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
        (Text("Made with ") + Text(Image(systemName: "heart.fill")).foregroundStyle(Theme.love)
            + Text(" by Aditya Deshmukh"))
            .font(.system(size: 16, weight: .semibold))
            .accessibilityLabel("Made with love by Aditya Deshmukh")
            .frame(maxWidth: .infinity)
    }
}

struct PodDisplayView: View {
    @AppStorage("podIdle") private var podIdle = "compass"
    @AppStorage("exitIcons") private var exitIcons = true
    @AppStorage("curves") private var curves = true
    @AppStorage("callAlert") private var callAlert = true
    @AppStorage("bottomLine") private var bottomLine = "arrival"
    @AppStorage("cycleSeconds") private var cycleSeconds = 5
    @AppStorage("nightMode") private var nightMode = "auto"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                RoundButton(icon: "chevron.left", name: "Back to settings", size: 48, fill: Theme.key) { dismiss() }
                Text("Pod display").font(.system(size: 30, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            .padding(20)
            Form {
                Section {
                    HStack(spacing: 12) {
                        choice("compass", "Compass", "location.north.circle")
                        choice("clock", "Clock", "clock")
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                } header: {
                    Text("When there's no route")
                } footer: {
                    Text("The compass starts once you move, and shows while this app is open. The Pod may reconnect when it goes back to the clock.")
                }
                .listRowBackground(Color.clear)
                Section("While riding") {
                    Toggle(isOn: $exitIcons) { IconLabel("Roundabout exit numbers", "arrow.triangle.2.circlepath") }
                    Toggle(isOn: $curves) { IconLabel("Bends in the road", "road.lanes") }
                    Toggle(isOn: $callAlert) { IconLabel("Incoming calls", "phone") }
                    Picker(selection: $bottomLine) {
                        Text("Arrival").tag("arrival")
                        Text("Distance left").tag("remaining")
                        Text("Alternate").tag("cycle")
                    } label: { IconLabel("Bottom line", "clock") }
                    if bottomLine == "cycle" {
                        Stepper("Change every \(cycleSeconds) s", value: $cycleSeconds, in: 2...30)
                    }
                    Picker(selection: $nightMode) {
                        Text("Auto").tag("auto")
                        Text("Day").tag("day")
                        Text("Night").tag("night")
                    } label: { IconLabel("Brightness", "moon") }
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
        }
        .background(Theme.panel)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func choice(_ value: String, _ name: String, _ icon: String) -> some View {
        Button { podIdle = value } label: {
            VStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 52, weight: .light)).foregroundStyle(Theme.go)
                IconLabel(name, podIdle == value ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).stroke(podIdle == value ? Theme.go : Theme.key, lineWidth: 2) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(podIdle == value ? .isSelected : [])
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
    @AppStorage("nextEarly") private var nextEarly = false

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                RoundButton(icon: "chevron.left", name: "Back to settings", size: 48, fill: Theme.key) { dismiss() }
                Text("Advanced").font(.system(size: 30, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            .padding(20)
            form
        }
        .background(Theme.panel)
        .toolbar(.hidden, for: .navigationBar)
        .onDisappear { driver.testIcon = nil }
    }

    private var form: some View {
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
            Section("Experimental") {
                Toggle("Show the following turn earlier", isOn: $nextEarly)
            }
            .listRowBackground(Theme.card)
            Section("Pod messages") {
                if link.log.isEmpty { Text("Nothing yet").foregroundStyle(Theme.dim) }
                ForEach(Array(link.log.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption.monospaced())
                }
            }
            .listRowBackground(Theme.card)
            Section {
                Button("Forget this Pod", role: .destructive) { link.forget() }
            } footer: {
                Text("Version \(version). Based on Cruizer by neo.")
            }
            .listRowBackground(Theme.card)
        }
        .scrollContentBackground(.hidden)
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}
