import Foundation

#if AMARAN
    let combined = false
#else
    let combined = true
#endif

extension Fixture {
    var isMesh: Bool { id.hasPrefix("mesh:") }
    var node: Int? { isMesh ? Int(id.dropFirst(5)) : nil }
}
enum Studio {
    enum PresetAction { case skip, apply, wakeThenApply }
    static func presetAction(_ value: Look, for f: Fixture, power: Bool?, infinity: Bool) -> PresetAction {
        if f.isMesh {
            guard !value.rgb && value.scene == nil else { return .skip }
            return power == true ? .apply : .wakeThenApply
        }
        if value.scene != nil && !infinity { return .skip }
        // The TL60 reports no live power state. Send absolute On, never a toggle.
        return .wakeThenApply
    }

    static func white(_ input: Look) -> Look {
        var value = input
        value.rgb = false
        value.scene = nil
        value.tint = 0
        value.temp = min(6500, max(2700, value.temp))
        return value
    }
    static func payload(_ command: Command, node: Int) -> [String: Any]? {
        switch command {
        case .power(let on): return ["id": node, "on": on]
        case .light(let l):
            guard !l.rgb, l.scene == nil else { return nil }
            return ["id": node, "brightness": l.brightness, "temp": white(l).temp]
        }
    }
}

extension Controller {
    var includesMesh: Bool { selected.contains { $0.isMesh } }
    var whiteOnly: Bool { selected.allSatisfy { $0.isMesh } }
    var colorTargets: [Fixture] { targets.filter { !$0.isMesh } }
    var meshIDs: Set<String> { Set(rig.lights.filter { $0.isMesh }.map(\.id)) }
    func migrate() {
        guard !defaults.bool(forKey: "imported.v1") else { return }
        let n = UserDefaults(suiteName: "local.chad.NeewerMini") ?? defaults
        let a = combined ? (UserDefaults(suiteName: "local.chad.VergeMini") ?? defaults) : defaults
        if let id = a.string(forKey: "verifiedProxy") { defaults.set(id, forKey: "verifiedProxy") }
        var list = [Look]()
        if combined {
            if let data = n.data(forKey: "rig.v1"),
                let state = try? JSONDecoder().decode(Rig.self, from: data)
            {
                rig = state
                for f in rig.lights {
                    if let bytes = n.data(forKey: f.id) { defaults.set(bytes, forKey: f.id) }
                }
            }
            if let data = n.data(forKey: "saved"),
                let items = try? JSONDecoder().decode([Look].self, from: data)
            {
                list = items
            }
        }
        let whites = LegacyPreset.load(a).map {
            Look(brightness: Double($0.brightness), temp: Double($0.temp))
        }
        list.append(contentsOf: whites)
        presets = Library(items: list)
        store()
        defaults.set(true, forKey: "imported.v1")
    }
    func found(_ node: Int, _ name: String) {
        let id = "mesh:\(node)"
        guard !rig.lights.contains(where: { $0.id == id }) else { return }
        if meshIDs.isEmpty && !defaults.bool(forKey: "meshAdded") {
            rig.lights.insert(Fixture(id: id, name: name), at: 0)
            defaults.set(true, forKey: "meshAdded")
            if rig.selection.isEmpty && !rig.all { choose([id]) }
        } else if nearby[id] != name {
            nearby[id] = name
        }
    }
    func received(_ r: Reading) {
        found(r.id, r.name)
        let id = "mesh:\(r.id)"
        lastMesh[id] = Date()
        guard meshIDs.contains(id) else { return }
        if connected.insert(id).inserted { diagnose() }
        guard Date() > (ignore[id] ?? .distantPast) else { return }
        let value = Look(brightness: r.brightness, temp: r.temp ?? applied[id]?.temp ?? 4500)
        if powers[id] != r.on { powers[id] = r.on }
        if applied[id] != value { applied[id] = value }
        if selected.count == 1 && selected.first?.id == id && !adjusting && look != value { look = value }
    }
    func lostMesh() {
        for id in meshIDs {
            connected.remove(id)
            powers[id] = nil
        }
        message = ""
    }
    func discoverMesh() {
        message = ""
        bridge?.pipe(["discover": true])
        if bridge?.connected == false { bridge?.radio.retry() }
    }
    func emitMesh(_ command: Command, id: String, node: Int) -> Bool {
        guard let packet = Studio.payload(command, node: node), let bridge, bridge.connected else {
            return false
        }
        ignore[id] = Date().addingTimeInterval(0.9)
        bridge.pipe(packet)
        switch command {
        case .power(let on): powers[id] = on
        case .light(let l): applied[id] = Studio.white(l)
        }
        return true
    }
}

extension Rig {
    @discardableResult
    mutating func moveLight(_ id: String, onto target: String) -> Bool {
        guard id != target,
            let start = lights.firstIndex(where: { $0.id == id }),
            let end = lights.firstIndex(where: { $0.id == target })
        else { return false }
        let fixture = lights.remove(at: start)
        lights.insert(fixture, at: end)
        return true
    }

    func tileSelection(_ id: String, extending: Bool) -> Set<String>? {
        guard lights.contains(where: { $0.id == id }) else { return nil }
        if !extending { return !all && selection == [id] ? nil : [id] }
        var ids = Set(selected.map(\.id))
        if ids.remove(id) == nil { ids.insert(id) }
        return ids.isEmpty ? nil : ids
    }
}
