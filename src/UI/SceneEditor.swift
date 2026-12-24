import AppKit
import SwiftUI

@MainActor final class SceneWindow: NSObject, NSWindowDelegate {
    static let shared = SceneWindow()
    private var window: NSWindow?

    func open(_ light: Controller, _ item: Snapshot? = nil) {
        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let draft = SceneDraft(item, rig: light.rig, applied: light.applied, playing: light.leafPlaying)
        let editor = StudioSceneEditor(light: light, initial: draft, existing: item != nil)
        let next = NSWindow(contentViewController: NSHostingController(rootView: editor))
        next.title = item == nil ? "New LightStudio Scene" : "Edit LightStudio Scene"
        next.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        next.isReleasedWhenClosed = false
        next.delegate = self
        next.setContentSize(NSSize(width: 790, height: 540))
        next.center()
        window = next
        NSApp.activate(ignoringOtherApps: true)
        next.makeKeyAndOrderFront(nil)
    }
    func close() { window?.close() }
    func windowWillClose(_ notification: Notification) { window = nil }
}

struct StudioSceneList: View {
    @ObservedObject var light: Controller
    var body: some View {
        if light.rig.snapshots.isEmpty {
            Text("Create a scene to set multiple lights at once.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(light.rig.snapshots) { item in
                        HStack(spacing: 4) {
                            Button {
                                light.recall(item)
                            } label: {
                                HStack(spacing: 8) {
                                    Text(item.name).fontWeight(.medium).lineLimit(1)
                                    Spacer()
                                    SceneSwatches(light: light, item: item)
                                }.padding(.leading, 10).frame(height: 32).contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(
                                !item.looks.keys.contains(where: light.connected.contains))
                            Button {
                                SceneWindow.shared.open(light, item)
                            } label: {
                                Image(systemName: "pencil").frame(width: 30, height: 32).contentShape(
                                    Rectangle())
                            }.buttonStyle(.plain).help("Edit " + item.name)
                        }.background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }.scrollBounceBehavior(.basedOnSize).frame(
                height: CGFloat(min(3, light.rig.snapshots.count) * 37 - 5))
        }
    }
}

private struct StudioSceneEditor: View {
    @ObservedObject var light: Controller
    let existing: Bool
    private var draft: SwiftUI.State<SceneDraft>
    private var feedback = SwiftUI.State(initialValue: "")
    private var confirm = SwiftUI.State(initialValue: false)
    init(light: Controller, initial: SceneDraft, existing: Bool) {
        self.light = light
        self.existing = existing
        draft = SwiftUI.State(initialValue: initial)
    }
    private var value: SceneDraft { draft.wrappedValue }
    private func setting(_ id: String) -> Binding<SceneSetting> {
        Binding(
            get: { value.settings[id] ?? SceneSetting(look: Look()) },
            set: {
                draft.wrappedValue.settings[id] = $0
                feedback.wrappedValue = ""
            })
    }
    private func include(_ f: Fixture, _ enabled: Bool) {
        if enabled {
            if value.settings[f.id] == nil {
                draft.wrappedValue.settings[f.id] = SceneSetting(look: light.applied[f.id] ?? f.steady)
            }
            draft.wrappedValue.included.insert(f.id)
            draft.wrappedValue.focus = f.id
        } else {
            draft.wrappedValue.included.remove(f.id)
        }
        feedback.wrappedValue = ""
    }
    private func summary(_ s: SceneSetting) -> String {
        if s.power == false { return "Off" }
        let mode =
            s.nanoleaf ?? s.look.scene?.name
            ?? (s.look.rgb ? "RGB · \(Int(s.look.hue))°" : "\(Int(s.look.temp)) K")
        return "\(Int(s.look.brightness))% · " + mode
    }
    private func device(_ f: Fixture) -> some View {
        let selected = value.focus == f.id
        let included = value.included.contains(f.id)
        return HStack(spacing: 8) {
            Toggle("Include " + f.name, isOn: Binding(get: { included }, set: { include(f, $0) }))
                .toggleStyle(.checkbox).labelsHidden()
            Button {
                draft.wrappedValue.focus = f.id
                feedback.wrappedValue = ""
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.name).fontWeight(.medium).lineLimit(1)
                        Text(included ? summary(setting(f.id).wrappedValue) : "Not included")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Circle().fill(light.connected.contains(f.id) ? Color.green : .secondary.opacity(0.5))
                        .frame(width: 7, height: 7).help(
                            light.connected.contains(f.id) ? "Connected" : "Offline")
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.padding(10).background(
            selected ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 9))
    }
    private func copy(_ from: Fixture) {
        let s = setting(from.id).wrappedValue
        let count = light.copySettings(s, from: from, to: &draft.wrappedValue)
        feedback.wrappedValue = "Copied to \(count) of \(value.included.count-1) other lights."
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Devices").font(.headline)
                Spacer()
                Button("All") {
                    let current = value.focus
                    for f in light.rig.lights { include(f, true) }
                    draft.wrappedValue.focus = current
                }.buttonStyle(.link)
                Button("None") { draft.wrappedValue.included.removeAll() }.buttonStyle(.link)
            }.padding(.horizontal, 9)
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(light.rig.lights) { f in device(f) }
                    ForEach(value.included.subtracting(light.rig.lights.map(\.id)).sorted(), id: \.self) {
                        id in
                        HStack {
                            Text("Missing light").foregroundStyle(.secondary)
                            Spacer()
                            Button("Remove") { draft.wrappedValue.included.remove(id) }
                        }
                    }
                }
            }
        }.padding(12).frame(width: 245).background(.quaternary.opacity(0.4))
    }
    private func save(_ apply: Bool) {
        guard let item = value.snapshot else { return }
        light.saveScene(item)
        if apply { light.recall(item) }
        SceneWindow.shared.close()
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "square.stack.3d.up.fill").font(.title2).foregroundStyle(Color.accentColor)
                TextField("Scene name", text: draft.projectedValue.name).textFieldStyle(.plain).font(
                    .title2.bold())
                Text("\(value.included.count) included").foregroundStyle(.secondary)
            }.padding(20)
            Divider()
            HStack(spacing: 0) {
                sidebar
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    if let f = light.rig.lights.first(where: { $0.id == value.focus }) {
                        HStack {
                            Text(f.name).font(.title3.bold())
                            Spacer()
                            if value.included.contains(f.id) {
                                Button("Use current") {
                                    setting(f.id).wrappedValue = SceneSetting(
                                        look: light.applied[f.id] ?? f.steady,
                                        power: light.powers[f.id] ?? true, nanoleaf: light.leafPlaying[f.id])
                                }
                            }
                        }
                        if value.included.contains(f.id) {
                            ScrollView {
                                SceneDeviceSettings(light: light, f: f, setting: setting(f.id)).id(f.id)
                                    .padding(.trailing, 6).padding(.vertical, 3)
                            }
                            HStack {
                                Button("Copy to other included lights") { copy(f) }.disabled(
                                    value.included.count < 2)
                                Text(feedback.wrappedValue).foregroundStyle(.secondary).font(.caption)
                            }
                        } else {
                            Spacer()
                            Button("Include this light") { include(f, true) }
                            Spacer()
                        }
                    } else {
                        Text("Choose a light to configure it.")
                    }
                }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            Divider()
            HStack {
                if existing {
                    Button(role: .destructive) {
                        confirm.wrappedValue = true
                    } label: {
                        Image(systemName: "trash")
                    }.help("Delete this LightStudio Scene")
                        .alert("Delete this LightStudio Scene?", isPresented: confirm.projectedValue) {
                            Button("Delete", role: .destructive) {
                                light.rig.snapshots.removeAll { $0.id == value.id }
                                SceneWindow.shared.close()
                            }
                            Button("Cancel", role: .cancel) {}
                        }
                }
                Text(
                    value.snapshot?.hasEffects == true
                        ? "Some scenes may flash." : "Save keeps the lights unchanged."
                )
                .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { SceneWindow.shared.close() }.keyboardShortcut(.cancelAction)
                Button("Save & Apply") { save(true) }.disabled(
                    value.snapshot == nil || value.included.isDisjoint(with: light.connected))
                Button("Save") { save(false) }.keyboardShortcut(.defaultAction).disabled(
                    value.snapshot == nil)
            }.padding(16)
        }.frame(minWidth: 740, minHeight: 510)
    }
}

private struct SceneDeviceSettings: View {
    @ObservedObject var light: Controller
    let f: Fixture
    @Binding var setting: SceneSetting

    private var mode: SceneSetting.Mode { setting.mode }
    private var rgbLook: Binding<Look> {
        Binding(
            get: { setting.look },
            set: { color in
                var next = setting
                next.look = color
                setting = next.switching(to: .rgb)
            })
    }
    private var names: [String] {
        var names = light.leafScenes[f.id] ?? []
        if let name = setting.nanoleaf, !names.contains(name) { names.append(name) }
        return names
    }
    private func select(_ mode: SceneSetting.Mode) {
        setting = setting.switching(to: mode, nativeName: names.first)
    }
    private func slider(
        _ title: String, _ binding: Binding<Double>, _ range: ClosedRange<Double>, _ unit: String,
        step: Double = 1
    ) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(binding.wrappedValue))\(unit)").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: binding, in: range, step: step).accessibilityLabel(title)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("Power", selection: $setting.power) {
                Text("On").tag(Optional(true))
                Text("Off").tag(Optional(false))
                Text("Keep current").tag(Bool?.none)
            }.pickerStyle(.segmented)
            if setting.power == false {
                Label("This light will turn off when the scene runs.", systemImage: "power")
                    .foregroundStyle(.secondary)
            } else {
                if !f.isMesh {
                    Picker("Mode", selection: Binding(get: { mode }, set: select)) {
                        Text("White").tag(SceneSetting.Mode.white)
                        if !f.isLeaf || light.leafInfo[f.id] == nil || light.leafInfo[f.id]?.state.hue != nil
                        {
                            Text("RGB color").tag(SceneSetting.Mode.rgb)
                        }
                        if f.isTube && (!f.legacy || mode == .effect) {
                            Text("Effects").tag(SceneSetting.Mode.effect)
                        }
                        if f.isLeaf {
                            Text("Nanoleaf Scenes").tag(SceneSetting.Mode.native).disabled(names.isEmpty)
                        }
                    }.pickerStyle(.segmented).labelsHidden()
                }
                if mode == .effect {
                    EffectParameters(
                        look: $setting.look,
                        scene: Binding(
                            get: { setting.look.scene ?? Scene() }, set: { setting.look.scene = $0 }))
                } else {
                    if mode == .native {
                        Picker(
                            "Nanoleaf Scene",
                            selection: Binding(
                                get: { setting.nanoleaf ?? "" }, set: { setting.nanoleaf = $0 })
                        ) {
                            ForEach(names, id: \.self) { Text($0).tag($0) }
                        }
                        if let name = setting.nanoleaf, light.leafScenes[f.id]?.contains(name) != true {
                            Text("Scene unavailable on this Nanoleaf. It will be skipped.").foregroundStyle(
                                .orange)
                        }
                    }
                    slider("Brightness", $setting.look.brightness, 1...100, "%")
                    if mode == .white
                        && (!f.isLeaf || light.leafInfo[f.id] == nil || light.leafInfo[f.id]?.state.ct != nil)
                    {
                        slider("Temperature", $setting.look.temp, light.sceneRange(f), " K", step: 100)
                        if f.isTube { slider("Green / magenta", $setting.look.tint, -50...50, "") }
                    } else if mode == .rgb {
                        HStack(spacing: 24) {
                            ColorWheel(look: rgbLook) { _ in }.padding(6)
                            VStack(spacing: 14) {
                                RoundedRectangle(cornerRadius: 6).fill(setting.look.tileColor).frame(
                                    height: 22)
                                slider("Hue", rgbLook.hue, 0...360, "°")
                                slider("Saturation", rgbLook.saturation, 0...100, "%")
                            }
                        }
                    }
                }
                if f.isLeaf {
                    Button("Refresh Nanoleaf Scenes") { light.leaf.loadScenes(f.id) }
                        .disabled(!light.connected.contains(f.id) || light.leafLoading.contains(f.id))
                    if let error = light.leafSceneErrors[f.id] { Text(error).font(.caption) }
                }
            }
        }
    }
}

struct SceneSwatches: View {
    @ObservedObject var light: Controller
    let item: Snapshot

    var body: some View {
        let fixtures = item.participants(in: light.rig)
        let strip = HStack(spacing: 4) {
            ForEach(fixtures) { fixture in
                if let look = item.looks[fixture.id] {
                    let native = item.nanoleaf?[fixture.id]
                    let off = item.power?[fixture.id] == false
                    let effect = native ?? look.scene?.name
                    let palette = native.map { light.leafPalettes[fixture.id]?[$0] ?? [] }
                    let setting =
                        look.rgb
                        ? "Hue \(Int(look.hue))°, saturation \(Int(look.saturation))%" : "\(Int(look.temp)) K"
                    let description =
                        fixture.name + " · "
                        + (off
                            ? "Off"
                            : (effect.map { $0 + " · May flash" } ?? "\(setting) · \(Int(look.brightness))%"))
                    let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
                    shape.fill(
                        LinearGradient(
                            colors: off ? [.black.opacity(0.45)] : colors(look, palette),
                            startPoint: .leading, endPoint: .trailing)
                    )
                    .brightness(off || native != nil ? 0 : -0.25 * (1 - look.brightness / 100))
                    .overlay {
                        if off || effect != nil {
                            Image(systemName: off ? "power" : "sparkles")
                                .font(.system(size: 10, weight: .bold)).foregroundStyle(.white).shadow(
                                    color: .black, radius: 1)
                        }
                    }
                    .overlay(shape.strokeBorder(.primary.opacity(0.17)))
                    .frame(width: fixtures.count > 5 ? 16 : 24, height: 18)
                    .help(description).accessibilityLabel(description)
                }
            }
        }
        ViewThatFits(in: .horizontal) {
            strip.fixedSize()
            ScrollView(.horizontal) { strip }.scrollIndicators(.hidden)
        }.frame(maxWidth: 140, alignment: .trailing).frame(height: 18)
    }

    private func colors(_ look: Look, _ native: [UInt32]?) -> [Color] {
        func white(_ kelvin: Double) -> Color {
            let warmth = min(1, max(-1, (5200 - kelvin) / 3200))
            return Color(
                red: 1 + min(0, warmth) * 0.4, green: 1 - abs(warmth) * 0.22, blue: 1 - max(0, warmth) * 0.65)
        }
        let spectrum: [Color] = [.pink, .orange, .cyan, .purple]
        if let native {
            return native.isEmpty
                ? spectrum
                : native.map(Color.init(nanoleafRGB:))
        }
        let rgb = Color(hue: look.hue / 360, saturation: look.saturation / 100, brightness: 1)
        guard let scene = look.scene else { return [look.rgb ? rgb : white(look.temp)] }
        switch scene.id {
        case 7, 9: return [rgb]
        case 10:
            let options: [[Color]] = [
                [.red], [.blue], [.red, .blue], [.white, .blue], [.red, .blue, .white],
            ]
            return options.indices.contains(scene.palette) ? options[scene.palette] : spectrum
        case 12:
            return (0...6).map { step in
                let hue = scene.startHue + (scene.endHue - scene.startHue) * Double(step) / 6
                return Color(hue: hue / 360, saturation: 1, brightness: 1)
            }
        case 13: return [white(scene.warm), white(scene.cool)]
        case 14 where scene.colorLoop: return [Color(hue: look.hue / 360, saturation: 1, brightness: 1)]
        case 16, 17: return spectrum
        default: return [white(look.temp)]
        }
    }
}
