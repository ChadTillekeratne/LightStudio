import Foundation

@main struct Tests {
    static func main() {
        let white = Look(brightness: 35, temp: 8000)
        precondition(Studio.payload(.light(white), node: 2)?["temp"] as? Double == 6500)
        precondition(Studio.payload(.light(Look(rgb: true)), node: 2) == nil)
        precondition(Studio.payload(.light(Look(scene: Scene())), node: 3) == nil)
        let desk = Fixture(id: "mesh:2", name: "Desk")
        let rim = Fixture(id: "mesh:37", name: "Rim")
        let tube = Fixture(id: "TL60", name: "Background")
        precondition(Studio.presetAction(white, for: desk, power: false, infinity: false) == .wakeThenApply)
        precondition(Studio.presetAction(white, for: desk, power: true, infinity: false) == .apply)
        precondition(Studio.presetAction(Look(rgb: true), for: desk, power: false, infinity: false) == .skip)
        let scene = Look(scene: Scene())
        precondition(Studio.presetAction(scene, for: desk, power: false, infinity: false) == .skip)
        precondition(Studio.presetAction(scene, for: tube, power: nil, infinity: false) == .skip)
        precondition(Studio.presetAction(scene, for: tube, power: false, infinity: true) == .wakeThenApply)
        precondition(Studio.presetAction(white, for: tube, power: nil, infinity: true) == .wakeThenApply)
        var rig = Rig(lights: [desk, rim, tube], all: true)
        precondition(rig.tileSelection(desk.id, extending: true) == [rim.id, tube.id])
        precondition(rig.tileSelection(tube.id, extending: false) == [tube.id])
        var single = Rig(lights: rig.lights, selection: [desk.id])
        precondition(single.tileSelection(desk.id, extending: true) == nil)
        precondition(single.tileSelection(tube.id, extending: true) == [desk.id, tube.id])
        single.selection.insert(tube.id)
        precondition(single.tileSelection(tube.id, extending: true) == [desk.id])
        precondition(single.tileSelection(rim.id, extending: false) == [rim.id])
        print("Tile selection tests passed")
        let online = Set(rig.lights.map(\.id))
        let commands = rig.commands(connected: online) { _ in .power(true) }
        precondition(commands.compactMap { $0.0.node } == [2, 37])
        rig.all = false
        rig.selection = [rim.id, tube.id]
        precondition(rig.targets(connected: online).map(\.id) == [rim.id, tube.id])
        precondition(rig.targets(connected: [desk.id, tube.id]).map(\.id) == [tube.id])
        let selected = rig.selection
        precondition(rig.moveLight(desk.id, onto: tube.id))
        precondition(rig.lights.map(\.id) == [rim.id, tube.id, desk.id])
        precondition(rig.selection == selected && !rig.all)
        let restored = try! JSONDecoder().decode(Rig.self, from: JSONEncoder().encode(rig))
        precondition(restored.lights.map(\.id) == rig.lights.map(\.id))
        precondition(!rig.moveLight("missing", onto: rim.id))
        precondition(!rig.moveLight(tube.id, onto: tube.id))
        rig.all = true
        precondition(rig.moveLight(desk.id, onto: rim.id))
        precondition(rig.all && rig.selected.map(\.id) == [desk.id, rim.id, tube.id])
        print("Light reordering and persistence passed")
        print("Mixed group routing, device capabilities, offline filtering passed")
    }
}
