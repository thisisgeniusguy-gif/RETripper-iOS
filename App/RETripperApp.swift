// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

@main
struct RETripperApp: App {
    @StateObject private var driver = PodDriver()

    var body: some Scene {
        WindowGroup {
            DashboardView(driver: driver, nav: driver.nav, link: driver.link)
                .preferredColorScheme(.dark)
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = true
                    driver.nav.startLocation()
                    driver.link.connect()
                }
        }
    }
}
