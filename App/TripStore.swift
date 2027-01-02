// SPDX-License-Identifier: GPL-3.0-or-later
import Combine
import Foundation

/// Saved rides, kept only on this iPhone. One small list file, plus one file of points for each ride.
final class TripStore: ObservableObject {
    @Published private(set) var trips: [Trip] = []

    private let folder: URL
    private let queue = DispatchQueue(label: "trips", qos: .utility)

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = base.appendingPathComponent("Trips", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: listFile), let saved = try? JSONDecoder().decode([Trip].self, from: data) {
            trips = saved
        }
    }

    var latest: Trip? { trips.max { $0.start < $1.start } }
    var meters: Double { trips.reduce(0) { $0 + $1.meters } }

    /// Adds a ride, or updates it if it's already saved.
    func save(_ trip: Trip, points: [TripPoint]) {
        guard trip.meters >= Trip.minimumMeters, points.count > 1 else { return }
        if let i = trips.firstIndex(where: { $0.id == trip.id }) { trips[i] = trip } else { trips.append(trip) }
        let list = trips, file = pointsFile(trip.id), listFile = listFile
        queue.async {
            try? JSONEncoder().encode(points).write(to: file, options: .atomic)
            try? JSONEncoder().encode(list).write(to: listFile, options: .atomic)
        }
    }

    func delete(_ id: UUID) {
        trips.removeAll { $0.id == id }
        let list = trips, file = pointsFile(id), listFile = listFile
        queue.async {
            try? FileManager.default.removeItem(at: file)
            try? JSONEncoder().encode(list).write(to: listFile, options: .atomic)
        }
    }

    func points(for id: UUID) -> [TripPoint] {
        queue.sync {
            (try? Data(contentsOf: pointsFile(id))).flatMap { try? JSONDecoder().decode([TripPoint].self, from: $0) } ?? []
        }
    }

    private var listFile: URL { folder.appendingPathComponent("trips.json") }
    private func pointsFile(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    #if DEBUG
    /// Made-up rides for the layout tests and screenshots.
    func addSamples() {
        trips.map(\.id).forEach(delete)
        for (i, name) in ["Fort Aguada", "Old Goa", "Anjuna Beach"].enumerated() {
            let start = Date().addingTimeInterval(-86400 * Double(1 + i * 20))
            let points = (0...400).map { k -> TripPoint in
                let t = Double(k)
                return TripPoint(time: start + t * 5, lat: 15.49 + t * 0.0003 + sin(t / 40) * 0.004,
                                 lon: 73.82 - t * 0.0002 + cos(t / 30 + Double(i)) * 0.004, altitude: 10,
                                 speed: 9 + 5 * sin(t / 15))
            }
            save(Trip(id: UUID(), name: name, start: start, end: start + 2000, meters: 18600 - Double(i) * 3700, topSpeed: 14,
                      bikeName: "Hunter 350", kmpl: 36.2, sketch: Trip.sketch(of: points)), points: points)
        }
    }
    #endif
}
