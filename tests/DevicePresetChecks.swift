import Foundation

@main struct DevicePresetChecks {
    @MainActor static func main() throws {
        let suite = "LightStudio.Tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let tube = Fixture(id: "tube-1", name: "Backlight")
        let desk = Fixture(id: "mesh:2", name: "Desk")
        let leaf = Fixture(id: "leaf:lamp", name: "Lamp")
        let fx = Look(scene: Scene())
        let rgb = Look(rgb: true, hue: 55)
        let white = Look(temp: 3800)
        var legacy = Library(items: [rgb, fx])
        legacy.rename(legacy.shelves[0].id, to: "Backlight")
        legacy.create("Sun")
        legacy.add(white)
        let original = try JSONEncoder().encode(legacy)
        defaults.set(original, forKey: "presetLibrary.v1")
        let app = Controller(testDefaults: defaults)
        app.rig.lights = [tube, desk, leaf]
        app.presets = legacy
        app.loadDevicePresets()
        precondition(app.presets.shelves[0].unsectioned)
        let sun = app.presets.shelves[1].tiles[0]
        let color = app.presets.shelves[2].tiles[0]
        let effect = app.presets.shelves[2].tiles[1]
        precondition(app.assigned(sun).map(\.id) == [desk.id])
        precondition(app.assigned(color).map(\.id) == [tube.id])
        app.setPresetTarget(effect.id, device: leaf, enabled: true)
        precondition(app.presets.tile(effect.id)?.deviceIDs == [tube.id])
        app.setPresetTarget(color.id, device: leaf, enabled: true)
        app.setPresetTarget(color.id, device: desk, enabled: true)
        precondition(app.presets.tile(color.id)?.deviceIDs == [tube.id, leaf.id])
        app.choose(leaf.id)
        app.recallPreset(color.id)
        precondition(app.rig.selection == [leaf.id] && app.look == rgb)
        app.setPresetTarget(color.id, device: leaf, enabled: false)
        app.setPresetTarget(color.id, device: tube, enabled: false)
        precondition(app.presets.tile(color.id)?.deviceIDs == [tube.id])
        app.choose(tube.id)
        app.look = white
        app.addPreset()
        let shared = app.presets.selected!
        precondition(app.presets.tile(shared)?.deviceIDs == [tube.id])
        app.setPresetTarget(shared, device: desk, enabled: true)
        app.setPresetTarget(shared, device: leaf, enabled: true)
        app.recallPreset(shared)
        precondition(app.presets.tile(shared)?.deviceIDs == [tube.id, desk.id, leaf.id])
        app.look = rgb
        precondition(!app.canUpdatePreset)
        app.look = Look(temp: 5100)
        precondition(app.canUpdatePreset)
        app.presets.update(app.look)
        app.store()
        app.rig.lights[0].name = "Renamed"
        app.rig.lights.reverse()
        let again = Controller(testDefaults: defaults)
        again.rig = app.rig
        again.loadDevicePresets()
        again.recallPreset(shared)
        precondition(again.rig.selection == [tube.id] && again.look.temp == 5100)
        precondition(
            again.presets.visible(for: [leaf.id], editing: false).flatMap(\.tiles).map(\.id) == [shared])
        for device in [leaf, desk, tube] {
            let normal = again.presets.visible(for: [device.id], editing: false)
            let editing = again.presets.visible(for: [device.id], editing: true)
            precondition(editing.flatMap(\.tiles).map(\.id) == normal.flatMap(\.tiles).map(\.id))
            precondition(editing.map(\.id) == normal.map(\.id))
        }
        var scoped = again.presets
        scoped.create("Empty")
        let editing = scoped.visible(for: [leaf.id], editing: true)
        precondition(editing.contains { $0.title == "Empty" && $0.tiles.isEmpty })
        precondition(editing.flatMap(\.tiles).map(\.id) == [shared])
        precondition(scoped.visible(for: ["unknown"], editing: true).flatMap(\.tiles).isEmpty)
        print("Edit retains device scope, shared presets and empty drop targets")
        precondition(defaults.data(forKey: "presetLibrary.v1") == original)
        let legacyScene = Snapshot(name: "Original", looks: [desk.id: white])
        let stored = try JSONEncoder().encode(legacyScene)
        let restored = try JSONDecoder().decode(Snapshot.self, from: stored)
        let old = SceneDraft(restored, rig: app.rig, applied: [:], playing: [:])
        precondition(old.snapshot?.power?[desk.id] == nil && old.included == [desk.id])
        var scene = SceneDraft(
            nil, rig: app.rig, applied: [desk.id: white, tube.id: rgb], playing: [leaf.id: "Aurora"])
        precondition(scene.included == [tube.id])
        scene.included = [leaf.id, desk.id, tube.id]
        var colors = scene
        colors.settings[leaf.id] = colors.settings[leaf.id]!.switching(to: .rgb)
        colors.settings[leaf.id]?.look.hue = 278
        colors.settings[leaf.id]?.look.saturation = 64
        colors.settings[tube.id] = SceneSetting(look: fx).switching(to: .rgb)
        colors.settings[tube.id]?.look.hue = 310
        let encodedRGB = try JSONEncoder().encode(colors.snapshot!)
        let storedRGB = try JSONDecoder().decode(Snapshot.self, from: encodedRGB)
        let reopened = SceneDraft(storedRGB, rig: app.rig, applied: [:], playing: [leaf.id: "Aurora"])
        precondition(reopened.settings[leaf.id]?.mode == .rgb && reopened.settings[tube.id]?.mode == .rgb)
        precondition(storedRGB.nanoleaf?[leaf.id] == nil)
        let fields = LeafAPI.payload(.light(storedRGB.looks[leaf.id]!), info: nil)!
        precondition((fields["hue"] as? [String: Int])?["value"] == 278)
        precondition((fields["sat"] as? [String: Int])?["value"] == 64 && fields["ct"] == nil)
        let bytes = Command.light(storedRGB.looks[tube.id]!).packet()
        precondition(bytes[1] == 0x86 && bytes[3] == 54 && bytes[4] == 1)
        print("Scene RGB switch from native and TL60 effects, persistence and color commands passed")
        scene.name = "Evening"
        scene.settings[leaf.id]?.look.brightness = 32
        scene.settings[tube.id]?.power = false
        let saved = scene.snapshot!
        precondition(saved.nanoleaf?[leaf.id] == "Aurora" && saved.looks[leaf.id]?.brightness == 32)
        precondition(saved.looks[desk.id] == white && saved.power?[tube.id] == false)
        app.saveScene(saved)
        let encoded = try JSONEncoder().encode(app.rig)
        let reloaded = try JSONDecoder().decode(Rig.self, from: encoded)
        var edit = SceneDraft(reloaded.snapshots[0], rig: reloaded, applied: [:], playing: [:])
        precondition(edit.settings == scene.settings && edit.id == saved.id)
        precondition(app.copySettings(edit.settings[leaf.id]!, from: leaf, to: &edit) == 0)
        precondition(app.copySettings(edit.settings[desk.id]!, from: desk, to: &edit) == 2)
        precondition(edit.settings.values.allSatisfy { $0.look == white && $0.nanoleaf == nil })
        edit.included.remove(tube.id)
        app.saveScene(edit.snapshot!)
        precondition(app.rig.snapshots.count == 1 && app.rig.snapshots[0].looks.count == 2)
        app.choose(tube.id)
        app.recall(app.rig.snapshots[0])
        precondition(app.rig.selection == [leaf.id])
        edit.included = []
        precondition(edit.snapshot == nil)
        print(
            "LightStudio Scene membership, per-light values, copying, legacy power and Nanoleaf Scenes passed"
        )
        app.choose(leaf.id)
        app.showingLeafScenes = true
        app.leafScenes[leaf.id] = ["Aurora", "Ocean"]
        app.look = Look(brightness: 37)
        let before = app.presets.items.count
        app.addPreset()
        precondition(app.presets.items.count == before)
        app.leafPlaying[leaf.id] = "Aurora"
        app.addPreset()
        let nativeID = app.presets.selected!
        app.setPresetTarget(nativeID, device: tube, enabled: true)
        precondition(app.presets.tile(nativeID)?.deviceIDs == [leaf.id])
        app.addPreset(scene: "Ocean")
        precondition(app.leafPlaying[leaf.id] == "Aurora")
        let savedLibrary = try JSONDecoder().decode(Library.self, from: defaults.data(forKey: "devicePresets.v2")!)
        precondition(savedLibrary.tile(nativeID)?.nanoleaf == "Aurora")
        precondition(savedLibrary.shelves[0].tiles.first?.nanoleaf == "Ocean")
        again.presets = savedLibrary
        again.recallPreset(nativeID)
        precondition(again.singleLeaf == leaf.id && again.showingLeafScenes && again.look.brightness == 37)
        precondition(!again.presets.changed(Look(rgb: true, brightness: 37), nanoleaf: "Aurora"))
        precondition(again.presets.changed(Look(brightness: 38), nanoleaf: "Aurora"))
        precondition(again.presets.changed(again.look, nanoleaf: "Ocean"))
        print("Nanoleaf native preset save, scope, recall and edits passed")
        print("Device preset mapping, multiple targets, compatibility, filtering and reload passed")
    }
}
