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
    // Missing power entries preserve the original snapshot behavior.
    var power: [String: Bool]?
    var nanoleaf: [String: String]?
    var hasEffects: Bool {
        looks.contains { id, look in power?[id] != false && (look.scene != nil || nanoleaf?[id] != nil) }
    }
    func participants(in rig: Rig) -> [Fixture] { rig.lights.filter { looks[$0.id] != nil } }
}

struct SceneSetting: Equatable {
    var look: Look
    var power: Bool? = true
    var nanoleaf: String?

    enum Mode: Hashable { case white, rgb, effect, native }
    var mode: Mode {
        if nanoleaf != nil { return .native }
        if look.scene != nil { return .effect }
        return look.rgb ? .rgb : .white
    }

    // Commit all mode fields together so an old effect cannot override RGB.
    func switching(to next: Mode, nativeName: String? = nil) -> SceneSetting {
        if next == .native && nativeName == nil { return self }
        var result = self
        result.nanoleaf = next == .native ? nativeName : nil
        result.look.scene = next == .effect ? (look.scene ?? Scene()) : nil
        result.look.rgb = next == .rgb
        return result
    }
}

struct SceneDraft {
    let id: UUID
    var name: String
    var included: Set<String>
    var settings: [String: SceneSetting]
    var focus: String?

    init(_ existing: Snapshot?, rig: Rig, applied: [String: Look], playing: [String: String]) {
        id = existing?.id ?? UUID()
        name = existing?.name ?? "Scene \(rig.snapshots.count+1)"
        included = Set(existing?.looks.keys.map { $0 } ?? rig.selected.map(\.id))
        settings = [:]
        focus = rig.lights.first(where: { included.contains($0.id) })?.id ?? rig.lights.first?.id
        for f in rig.lights {
            settings[f.id] = SceneSetting(look: applied[f.id] ?? f.steady, nanoleaf: playing[f.id])
        }
        if let existing {
            for (key, value) in existing.looks {
                settings[key] = SceneSetting(
                    look: value, power: existing.power?[key], nanoleaf: existing.nanoleaf?[key])
            }
        }
    }
    var snapshot: Snapshot? {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let entries = settings.filter { included.contains($0.key) }
        guard !entries.isEmpty, !title.isEmpty else { return nil }
        return Snapshot(
            id: id, name: title, looks: entries.mapValues(\.look),
            power: entries.compactMapValues(\.power), nanoleaf: entries.compactMapValues(\.nanoleaf))
    }
}

struct Rig: Codable {
    var lights = [Fixture]()
    var selection = Set<String>()
    var all = false
    var snapshots = [Snapshot]()
    // Keep the legacy storage format, but resolve old groups in device order.
    var selected: [Fixture] {
        guard let light = lights.first(where: { all || selection.contains($0.id) }) ?? lights.first
        else { return [] }
        return [light]
    }
    mutating func normalizeSelection() {
        selection = Set(selected.map(\.id))
        all = false
    }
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
