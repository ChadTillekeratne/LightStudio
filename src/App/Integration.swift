import Foundation

#if AMARAN
    let combined = false
#else
    let combined = true
#endif

extension Fixture {
    var isLeaf: Bool { id.hasPrefix("leaf:") }
    var isGovee: Bool { id.hasPrefix("govee:") }
    var isTube: Bool { !isGovee && !isMesh && !isLeaf }
    var isMesh: Bool { id.hasPrefix("mesh:") }
    var node: Int? { isMesh ? Int(id.dropFirst(5)) : nil }
}
enum Studio {
    enum PresetAction { case skip, apply, wakeThenApply }
    static func presetAction(_ value: Look, for f: Fixture, power: Bool?, infinity: Bool) -> PresetAction {
        if f.isGovee || f.isLeaf {
            guard value.scene == nil else { return .skip }
            return power == true ? .apply : .wakeThenApply
        }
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
    var includesLeaf: Bool { selected.contains(where: \.isLeaf) }
    var whiteRange: ClosedRange<Double> {
        var result: ClosedRange<Double> =
            includesMesh
            ? 2700...6500 : includesGovee ? 2000...9000 : includesTube ? 2500...10000 : 1000...10000
        for f in selected where f.isLeaf {
            let r = leafInfo[f.id]?.range ?? 1200...6500
            let low = max(result.lowerBound, r.lowerBound)
            let high = min(result.upperBound, r.upperBound)
            if low < high { result = low...high }
        }
        return result
    }
    var includesGovee: Bool { selected.contains(where: \.isGovee) }
    var includesTube: Bool { selected.contains(where: \.isTube) }
    var includesMesh: Bool { selected.contains { $0.isMesh } }
    var whiteOnly: Bool { selected.allSatisfy { $0.isMesh } }
    var colorTargets: [Fixture] { targets.filter { $0.isTube } }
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
        saveLegacyLibrary()
        defaults.set(true, forKey: "imported.v1")
    }
    func found(_ node: Int, _ name: String) {
        let id = "mesh:\(node)"
        guard !rig.lights.contains(where: { $0.id == id }) else { return }
        if meshIDs.isEmpty && !defaults.bool(forKey: "meshAdded") {
            rig.lights.insert(Fixture(id: id, name: name), at: 0)
            defaults.set(true, forKey: "meshAdded")
            if rig.selection.isEmpty && !rig.all { choose(id) }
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
    // Offset is measured in rows, relative to the handle where the drag began.
    func dropTarget(for id: String, offset: CGFloat) -> String? {
        guard let start = lights.firstIndex(where: { $0.id == id }) else { return nil }
        let end = min(lights.count - 1, max(0, start + Int(offset.rounded())))
        return start == end ? nil : lights[end].id
    }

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

}

extension Fixture {
    func acceptsPreset(_ look: Look) -> Bool {
        if look.scene != nil { return isTube }
        return !look.rgb || !isMesh
    }
}

extension Controller {
    func loadDevicePresets() {
        if let data = defaults.data(forKey: "devicePresets.v2"),
            let library = try? JSONDecoder().decode(Library.self, from: data), !library.shelves.isEmpty
        {
            presets = library
            presets.prepareDevicePresets()
            return
        }
        guard !rig.lights.isEmpty else { return }
        let devices = rig.lights
        for section in presets.shelves {
            for tile in section.tiles {
                let compatible = devices.filter { $0.acceptsPreset(tile.look) }
                let named = compatible.filter {
                    $0.name.localizedCaseInsensitiveCompare(section.title) == .orderedSame
                }
                let white = compatible.filter(\.isMesh)
                let dedicatedWhite =
                    presets.shelves.count > 1 && white.count == 1
                    && section.tiles.allSatisfy { !$0.look.rgb && $0.look.scene == nil }
                let mapped = !named.isEmpty ? named : dedicatedWhite ? white : compatible
                presets.assign(Set(mapped.map(\.id)), to: tile.id)
            }
        }
        presets.prepareDevicePresets()
        store()
    }

    var currentNativeScene: String? {
        guard showingLeafScenes, let id = singleLeaf, let name = leafPlaying[id],
            leafScenes[id]?.contains(name) == true else { return nil }
        return name
    }

    func supports(_ device: Fixture, look: Look, native: String?) -> Bool {
        guard let native else { return device.acceptsPreset(look) }
        return device.isLeaf && leafScenes[device.id]?.contains(native) == true
    }

    func assigned(_ tile: Tile) -> [Fixture] {
        rig.lights.filter {
            tile.deviceIDs?.contains($0.id) == true
                && (tile.nanoleaf != nil ? $0.isLeaf : $0.acceptsPreset(tile.look))
        }
    }

    func addPreset(to section: UUID? = nil, scene: String? = nil) {
        let native = scene ?? currentNativeScene
        guard !showingLeafScenes || native != nil else { return }
        let ids = Set(selected.filter { supports($0, look: look, native: native) }.map(\.id))
        guard !ids.isEmpty else { return }
        presets.add(look, nanoleaf: native, to: section)
        if let id = presets.selected { presets.assign(ids, to: id) }
        if scene != nil { presets.selected = nil }
        store()
    }

    func setPresetTarget(_ id: UUID, device: Fixture, enabled: Bool) {
        guard let tile = presets.tile(id), !enabled || supports(device, look: tile.look, native: tile.nanoleaf) else { return }
        var ids = tile.deviceIDs ?? []
        if enabled { ids.insert(device.id) } else { ids.remove(device.id) }
        guard rig.lights.contains(where: { ids.contains($0.id) && (tile.nanoleaf != nil ? $0.isLeaf : $0.acceptsPreset(tile.look)) }) else {
            return
        }
        presets.assign(ids, to: id)
        if presets.selected == id { presets.selected = nil }
        store()
    }

    func recallPreset(_ id: UUID) {
        guard let tile = presets.tile(id) else { return }
        let devices = assigned(tile)
        guard !devices.isEmpty else { return }
        focusParticipant(devices)
        presets.selected = id
        look = whiteOnly ? Studio.white(tile.look) : tile.look
        if let name = tile.nanoleaf {
            showingLeafScenes = true
            for device in devices where connected.contains(device.id) {
                if !leaf.effect(name, id: device.id, brightness: tile.look.brightness) {
                    leafSceneErrors[device.id] = "“\(name)” unavailable. Refresh scenes and try again."
                }
            }
        } else {
            applyPreset(tile.look, to: devices)
        }
    }

    var canUpdatePreset: Bool {
        guard let id = presets.selected, let tile = presets.tile(id) else { return false }
        guard !showingLeafScenes || currentNativeScene != nil else { return false }
        return assigned(tile).allSatisfy { supports($0, look: look, native: currentNativeScene) }
    }
}

extension Controller {
    func copySettings(_ s: SceneSetting, from: Fixture, to draft: inout SceneDraft) -> Int {
        var count = 0
        for f in rig.lights where draft.included.contains(f.id) && f.id != from.id {
            if s.power != false {
                guard f.acceptsPreset(s.look), s.look.scene == nil || !f.legacy else { continue }
                if let name = s.nanoleaf, !f.isLeaf || leafScenes[f.id]?.contains(name) != true { continue }
                if s.look.rgb && f.isLeaf && leafInfo[f.id]?.state.hue == nil { continue }
            }
            var next = s
            if s.power == false {
                next = draft.settings[f.id] ?? SceneSetting(look: f.steady)
                next.power = false
            } else if s.nanoleaf == nil && s.look.scene == nil {
                let range = sceneRange(f)
                next.look.temp = min(range.upperBound, max(range.lowerBound, s.look.temp))
                if !f.isTube { next.look.tint = 0 }
            }
            draft.settings[f.id] = next
            count += 1
        }
        return count
    }

    func sceneRange(_ f: Fixture) -> ClosedRange<Double> {
        if f.isMesh { return 2700...6500 }
        if f.isLeaf { return leafInfo[f.id]?.range ?? 1200...6500 }
        if f.isGovee { return 2000...9000 }
        return 2500...10000
    }
}
