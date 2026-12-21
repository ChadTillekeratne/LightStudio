import Foundation

struct Fixture: Codable, Identifiable {
    let id: String
    var name: String
    var legacy = false
    var steady = Look()
}

struct Snapshot: Codable, Identifiable {
    var id = UUID()
    var name: String
    var looks: [String: Look]
    var hasEffects: Bool { looks.values.contains { $0.scene != nil } }
}

struct Rig: Codable {
    var lights = [Fixture]()
    var selection = Set<String>()
    var all = false
    var snapshots = [Snapshot]()
    var selected: [Fixture] { lights.filter { all || selection.contains($0.id) } }
    func targets(connected: Set<String>) -> [Fixture] {
        selected.filter { connected.contains($0.id) }
    }
    func commands(connected: Set<String>, make: (Fixture) -> Command?) -> [(Fixture, Command)] {
        targets(connected: connected).compactMap { fixture in
            make(fixture).map { (fixture, $0) }
        }
    }
    mutating func remove(_ id: String) {
        guard lights.contains(where: { $0.id == id }) else { return }
        lights.removeAll { $0.id == id }
        selection.remove(id)
        if selection.isEmpty, let first = lights.first { selection = [first.id] }
        if lights.isEmpty { all = false }
    }
}
