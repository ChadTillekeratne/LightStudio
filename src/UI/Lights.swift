import AppKit
import SwiftUI
import UniformTypeIdentifiers

private struct LightDrag: Codable, Transferable {
    let id: String
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(
            contentType: UTType(exportedAs: "local.chad.lightstudio.light-order", conformingTo: .data)
        ).visibility(.ownProcess)
    }
}

private struct LightDrop: ViewModifier {
    @ObservedObject var light: Controller
    let id: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var targeted = SwiftUI.State<Bool>(initialValue: false)

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted.wrappedValue {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.accentColor.opacity(0.14))
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                        .allowsHitTesting(false)
                }
            }
            .dropDestination(for: LightDrag.self) { items, _ in
                guard let item = items.first else { return false }
                return withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    light.rig.moveLight(item.id, onto: id)
                }
            } isTargeted: {
                targeted.wrappedValue = $0
            }
    }
}

struct LightSelector: View {
    @ObservedObject var light: Controller

    private func tile(_ f: Fixture) -> some View {
        let selected = light.selected.contains { $0.id == f.id }
        let online = light.connected.contains(f.id)
        let name = f.name.isEmpty ? (f.isMesh ? "amaran" : "TL60 RGB") : f.name
        let display = name.hasPrefix("amaran Verge Max") ? String(name.dropFirst(7)) : name
        return Button {
            let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
            if let ids = light.rig.tileSelection(f.id, extending: flags.contains(.command)) {
                light.choose(ids)
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: f.isMesh ? "sun.max.fill" : "lightbulb.fill")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(display).font(.callout.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                    HStack(spacing: 4) {
                        Circle().fill(online ? Color.green : .secondary).frame(width: 6, height: 6)
                        Text(online ? "Connected" : "Offline").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 9).frame(height: 48)
            .background(
                selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.045),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10).strokeBorder(
                    selected ? Color.accentColor : .clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }.buttonStyle(ChoiceStyle())
            .accessibilityLabel(name).accessibilityValue(online ? "Connected" : "Offline")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help("Click to select " + name + ". Command-click to change the group. Drag to reorder.")
            .draggable(LightDrag(id: f.id)) {
                Text(name).padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
            .modifier(LightDrop(light: light, id: f.id))
    }

    var body: some View {
        VStack(spacing: 9) {
            ScrollView {
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: 7),
                        count: min(2, max(1, light.rig.lights.count))), spacing: 7
                ) {
                    ForEach(light.rig.lights) { f in tile(f) }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: CGFloat(min(3, (light.rig.lights.count + 1) / 2) * 55 - 7))
            HStack(spacing: 8) {
                Button {
                    if !light.rig.all { light.choose([], all: true) }
                } label: {
                    Label("All lights", systemImage: "square.stack.3d.up")
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 9).frame(height: 30)
                        .foregroundStyle(light.rig.all ? Color.accentColor : Color.primary)
                        .background(
                            light.rig.all ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.045),
                            in: Capsule()
                        )
                        .overlay(Capsule().strokeBorder(light.rig.all ? Color.accentColor : .clear))
                        .contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityAddTraits(light.rig.all ? .isSelected : [])
                Button {
                    light.managing = true
                } label: {
                    Label("Manage", systemImage: "slider.horizontal.3").font(.callout)
                }.buttonStyle(.plain).help("Manage lights, groups and scenes")
                Spacer(minLength: 0)
                powerControls
            }
            if !light.ready || light.selected.count > 1 || light.message.contains("failed") {
                Text(light.status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    private var powerControls: some View {
        HStack(spacing: 2) {
            ForEach([true, false], id: \.self) { enabled in
                Button {
                    light.send(.power(enabled))
                } label: {
                    Text(enabled ? "On" : "Off")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(light.on == enabled ? Color.white : Color.primary)
                        .frame(width: 40, height: 27)
                        .background(light.on == enabled ? Color.accentColor : .clear, in: Capsule())
                        .contentShape(Capsule())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(light.on == enabled ? .isSelected : [])
            }
        }.padding(3).background(.primary.opacity(0.08), in: Capsule())
            .disabled(!light.ready)
    }
}

private struct ChoiceStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Highlight(label: configuration.label, pressed: configuration.isPressed)
    }
    private struct Highlight: View {
        let label: ButtonStyleConfiguration.Label
        let pressed: Bool
        private var hovered = SwiftUI.State<Bool>(initialValue: false)
        private var hover: Bool { hovered.wrappedValue }
        var body: some View {
            label.background(
                .primary.opacity(pressed ? 0.12 : hover ? 0.065 : 0), in: RoundedRectangle(cornerRadius: 8)
            )
            .onHover { hovered.wrappedValue = $0 }
            .animation(.easeOut(duration: 0.1), value: hover)
        }
    }
}

struct Lights: View {
    @ObservedObject var light: Controller
    func fixture(_ f: Fixture) -> Binding<Fixture> {
        Binding(
            get: { light.rig.lights.first { $0.id == f.id } ?? f },
            set: { value in
                if let i = light.rig.lights.firstIndex(where: { $0.id == f.id }) {
                    light.rig.lights[i] = value
                }
            })
    }
    func row(_ f: Fixture) -> some View {
        let field = fixture(f)
        return HStack(spacing: 9) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.secondary).frame(width: 20, height: 35)
                .contentShape(Rectangle())
                .help("Drag to reorder lights")
                .draggable(LightDrag(id: f.id)) {
                    Text(f.name).padding(10).background(
                        .regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                }
            VStack(alignment: .leading, spacing: 4) {
                TextField("Light name", text: field.name).textFieldStyle(.plain).fontWeight(.medium)
                HStack(spacing: 5) {
                    Circle().fill(light.connected.contains(f.id) ? Color.green : .secondary).frame(
                        width: 6, height: 6)
                    Text(light.connected.contains(f.id) ? "Connected" : "Offline")
                    Text(f.isMesh ? "· amaran" : "· NEEWER " + String(f.id.suffix(4)))
                }.font(.caption).foregroundStyle(.secondary)
            }
            Menu {
                Button("Control only this light") {
                    light.choose([f.id])
                    light.managing = false
                }
                if !f.isMesh { Toggle("Standard mode", isOn: field.legacy) }
                Divider()
                Button("Forget light", role: .destructive) { light.forget(f.id) }
            } label: {
                Image(systemName: "ellipsis").frame(width: 26, height: 24)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Light options")
        }.padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            .modifier(LightDrop(light: light, id: f.id))
    }
    func sceneRow(_ item: Snapshot) -> some View {
        HStack {
            VStack(alignment: .leading) {
                TextField(
                    "Scene name",
                    text: Binding(
                        get: { light.rig.snapshots.first { $0.id == item.id }?.name ?? item.name },
                        set: { v in
                            if let i = light.rig.snapshots.firstIndex(where: { $0.id == item.id }) {
                                light.rig.snapshots[i].name = v
                            }
                        })
                ).textFieldStyle(.plain)
                Text("\(item.looks.count) lights" + (item.hasEffects ? " · May flash" : "")).font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button(item.hasEffects ? "Start FX" : "Apply") { light.recall(item) }
                .disabled(!light.targets.contains { item.looks[$0.id] != nil })
            Button {
                light.rig.snapshots.removeAll { $0.id == item.id }
            } label: {
                Image(systemName: "trash")
            }
        }.disabled(light.selected.isEmpty)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Manage Lights").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(light.rig.lights) { f in row(f) }
                    Divider()
                    MeshSetup(light: light)
                    if combined {
                        HStack {
                            Text("Nearby TL60s").bold()
                            Spacer()
                            Image(systemName: "antenna.radiowaves.left.and.right")
                        }
                        if !light.nearby.keys.contains(where: { !$0.hasPrefix("mesh:") }) {
                            Text(
                                light.radioStatus.isEmpty
                                    ? "Scanning for additional lights…" : light.radioStatus
                            ).foregroundStyle(.secondary)
                        }
                        ForEach(light.nearby.keys.sorted().filter { !$0.hasPrefix("mesh:") }, id: \.self) {
                            id in
                            HStack {
                                Text(light.nearby[id] ?? "TL60").lineLimit(1)
                                Text(String(id.suffix(4))).font(.caption)
                                Spacer()
                                Button("Add") { light.add(id) }
                            }
                        }
                    }
                    Divider()
                    HStack {
                        Text("Saved scenes").bold()
                        Spacer()
                        Button("Save selection") { light.capture() }.disabled(light.selected.isEmpty)
                    }
                    Text(
                        "Saves each selected light’s last settings in Mini. Apply affects only selected, connected lights. Power stays unchanged."
                    ).font(.caption).foregroundStyle(.secondary)
                    ForEach(light.rig.snapshots) { item in sceneRow(item) }
                }.padding(.vertical, 4)
            }.frame(height: 320)
            HStack {
                Text(light.status).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { light.managing = false }.buttonStyle(.borderedProminent)
            }
        }
    }
}
