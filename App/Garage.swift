// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import SwiftUI

/// The saved bikes. There is always at least one, and each remembers its own Pod.
final class Garage: ObservableObject {
    @Published private(set) var bikes: [Bike] { didSet { save() } }
    @Published private(set) var activeID: UUID { didSet { save() } }

    /// Called with the chosen bike's Pod when the rider switches bikes.
    var onSelect: ((UUID?) -> Void)?

    var active: Bike { bikes.first { $0.id == activeID } ?? bikes[0] }

    /// `pairedPod` is the Pod remembered by versions that had no bike list.
    init(pairedPod: UUID?) {
        let defaults = UserDefaults.standard
        let stored = defaults.data(forKey: "bikes").flatMap { try? JSONDecoder().decode([Bike].self, from: $0) } ?? []
        let list = stored.isEmpty ? [Bike(name: "My bike", podID: pairedPod)] : stored
        let saved = defaults.string(forKey: "activeBike").flatMap(UUID.init(uuidString:))
        bikes = list
        activeID = list.first { $0.id == saved }?.id ?? list[0].id
    }

    func select(_ id: UUID) {
        guard id != activeID, bikes.contains(where: { $0.id == id }) else { return }
        activeID = id
        onSelect?(active.podID)
    }

    func add() { bikes.append(Bike(name: "Bike \(bikes.count + 1)")) }

    func remove(_ id: UUID) {
        guard bikes.count > 1 else { return }
        if id == activeID, let other = bikes.first(where: { $0.id != id }) { select(other.id) }
        bikes.removeAll { $0.id == id }
    }

    func setPod(_ pod: UUID?) {
        guard let i = bikes.firstIndex(where: { $0.id == activeID }) else { return }
        bikes[i].podID = pod
    }

    func binding(for bike: Bike) -> Binding<Bike> {
        Binding(get: { self.bikes.first { $0.id == bike.id } ?? bike },
                set: { new in
                    if let i = self.bikes.firstIndex(where: { $0.id == bike.id }) { self.bikes[i] = new }
                })
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(bikes), forKey: "bikes")
        UserDefaults.standard.set(activeID.uuidString, forKey: "activeBike")
    }
}
