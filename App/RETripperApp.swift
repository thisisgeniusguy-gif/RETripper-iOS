// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

@main
struct RETripperApp: App {
    @StateObject private var driver = PodDriver()

    #if DEBUG
    init() {
        if UserDefaults.standard.bool(forKey: "resetData"), let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
    }
    #endif

    var body: some Scene {
        WindowGroup {
            DashboardView(driver: driver, nav: driver.nav, link: driver.link, trips: driver.trips)
                .preferredColorScheme(.dark)
                .tint(Theme.go)
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = true
                    #if DEBUG
                    if UserDefaults.standard.bool(forKey: "sampleTrips") { driver.trips.addSamples() }
                    if UserDefaults.standard.bool(forKey: "fakeRoute") { return driver.nav.startFakeRoute() }
                    if UserDefaults.standard.bool(forKey: "offline") { return } // no GPS or Bluetooth prompts
                    #endif
                    driver.nav.startLocation()
                    #if DEBUG
                    if UserDefaults.standard.bool(forKey: "demo") { return demo() } // for CI screenshots
                    #endif
                    driver.link.connect()
                }
        }
    }

    #if DEBUG
    /// Waits for a position, then simulates a ride in Thane.
    private func demo() {
        guard driver.nav.position != nil else {
            Task { try? await Task.sleep(for: .seconds(1)); demo() }
            return
        }
        guard UserDefaults.standard.string(forKey: "screen") == nil else { return }
        driver.nav.go(to: .init(name: "Demo", detail: "", point: GeoPoint(lat: 19.1860, lon: 72.9756)))
        Task { try? await Task.sleep(for: .seconds(10)); driver.nav.toggleSimulation() }
        guard UserDefaults.standard.bool(forKey: "wrongTurn") else { return }
        Task { try? await Task.sleep(for: .seconds(20)); driver.nav.simulateWrongTurn() }
    }
    #endif
}
