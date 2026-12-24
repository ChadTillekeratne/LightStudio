import AppKit
import SwiftUI

private struct TileFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct LightSelector: View {
    private let columnCount = 3
    @ObservedObject var light: Controller

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var destination: String?
    private var frames = SwiftUI.State(initialValue: [String: CGRect]())

    private func reorder(_ id: String) -> some Gesture {
        func target(_ point: CGPoint) -> String? {
            frames.wrappedValue.first { $0.key != id && $0.value.contains(point) }?.key
        }
        return DragGesture(minimumDistance: 4, coordinateSpace: .named("deviceGrid"))
            .updating($destination) { drag, destination, _ in
                destination = target(drag.location)
            }
            .onEnded { drag in
                guard let other = target(drag.location) else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    _ = light.rig.moveLight(id, onto: other)
                }
            }
    }

    private func tile(_ f: Fixture) -> some View {
        let selected = light.selected.contains { $0.id == f.id }
        let online = light.connected.contains(f.id)
        let name =
            f.name.isEmpty
            ? (f.isMesh ? "amaran" : (f.isGovee ? "Govee" : (f.isLeaf ? "Nanoleaf" : "TL60 RGB"))) : f.name
        let display = name.hasPrefix("amaran Verge Max") ? String(name.dropFirst(7)) : name
        return Button {
            if !selected { light.choose(f.id) }
        } label: {
            VStack(spacing: 4) {
                Text(display).font(.callout.weight(.semibold)).lineLimit(1)
                    .minimumScaleFactor(0.85).truncationMode(.middle)
                HStack(spacing: 4) {
                    Circle().fill(online ? Color.green : .secondary).frame(width: 6, height: 6)
                    Text(online ? "Connected" : "Offline").font(.caption2).foregroundStyle(.secondary)
                    if selected {
                        Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(Color.accentColor)
                    }
                }.lineLimit(1)
            }
            .padding(.horizontal, 5).frame(minWidth: 0, maxWidth: .infinity).frame(height: 48)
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
            .help("Click to select " + name + ". Drag to reorder.")
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: TileFrames.self, value: [f.id: proxy.frame(in: .named("deviceGrid"))])
                }
            }
            .overlay {
                if destination == f.id {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.accentColor.opacity(0.14))
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                        .allowsHitTesting(false)
                }
            }
            .highPriorityGesture(reorder(f.id))
    }

    var body: some View {
        VStack(spacing: 9) {
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 8), count: columnCount),
                    spacing: 7
                ) {
                    ForEach(light.rig.lights) { f in tile(f) }
                }.coordinateSpace(name: "deviceGrid")
                .onPreferenceChange(TileFrames.self) { frames.wrappedValue = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: CGFloat(min(3, (max(1, light.rig.lights.count) + columnCount - 1) / columnCount) * 55 - 7))
            powerControls
            if !light.ready || light.message.contains("failed") {
                Text(light.status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    private var powerControls: some View {
        HStack(spacing: 0) {
            ForEach([true, false], id: \.self) { enabled in
                Button {
                    light.send(.power(enabled))
                } label: {
                    Text(enabled ? "On" : "Off")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(light.on == enabled ? Color.white : Color.primary)
                        .frame(maxWidth: .infinity).frame(height: 27)
                        .background(light.on == enabled ? Color.accentColor : .clear, in: Capsule())
                        .contentShape(Rectangle())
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
    private static let rowHeight: CGFloat = 34
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var destination: String?

    private func reorder(_ id: String) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("managedLights"))
            .updating($destination) { drag, target, _ in
                target = light.rig.dropTarget(for: id, offset: drag.translation.height / Self.rowHeight)
            }
            .onEnded { drag in
                guard let target = light.rig.dropTarget(
                    for: id, offset: drag.translation.height / Self.rowHeight
                ) else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    _ = light.rig.moveLight(id, onto: target)
                }
            }
    }

    func row(_ f: Fixture) -> some View {
        let field = fixture(f)
        return HStack(spacing: 7) {
            Image(systemName: "line.3.horizontal")
                .font(.callout).foregroundStyle(.secondary).frame(width: 26, height: Self.rowHeight)
                .contentShape(Rectangle())
                .help("Drag to reorder lights")
                .highPriorityGesture(reorder(f.id))
            Circle().fill(light.connected.contains(f.id) ? Color.green : Color.secondary.opacity(0.5))
                .frame(width: 7, height: 7)
                .help(light.connected.contains(f.id) ? "Connected" : "Offline")
            TextField("Light name", text: field.name).textFieldStyle(.plain).fontWeight(.medium)
            Text(f.isMesh ? "amaran" : f.isLeaf ? "Nanoleaf" : f.isGovee ? "Govee" : "NEEWER")
                .font(.caption2).foregroundStyle(.secondary)
            Menu {
                Button("Control only this light") {
                    light.choose(f.id)
                    light.managing = false
                }
                if f.isTube { Toggle("Standard mode", isOn: field.legacy) }
                Divider()
                Button("Forget light", role: .destructive) { light.forget(f.id) }
            } label: {
                Image(systemName: "ellipsis").frame(width: 26, height: 24)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Light options")
        }.padding(.horizontal, 6).frame(height: Self.rowHeight)
            .background(
                Color.accentColor.opacity(destination == f.id ? 0.2 : 0),
                in: RoundedRectangle(cornerRadius: 8)
            )
    }
    func sceneRow(_ item:Snapshot) -> some View {
        HStack {
            VStack(alignment:.leading,spacing:2) {
                Text(item.name).lineLimit(1)
                Text("\(item.looks.count) lights" + (item.hasEffects ? " · May flash" : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            SceneSwatches(light: light, item: item)
            Button("Edit…") { SceneWindow.shared.open(light,item) }
            Button("Apply") { light.recall(item) }
                .disabled(!item.looks.keys.contains(where:light.connected.contains))
        }
    }
    private enum SectionID { case mesh, tube, govee, leaf, scenes, access }
    private var expanded = SwiftUI.State<SectionID?>(initialValue: nil)
    private var showLights = SwiftUI.State<Bool>(initialValue: true)

    private func section<Content: View>(
        _ id: SectionID, _ title: String, _ symbol: String,
        _ color: Color, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    expanded.wrappedValue = expanded.wrappedValue == id ? nil : id
                }
                if expanded.wrappedValue == .access { light.checkAccess() }
                if expanded.wrappedValue == .leaf { light.leaf.scan() }
                if expanded.wrappedValue == .govee { light.govee.scan() }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: symbol).foregroundStyle(color).frame(width: 20)
                    Text(title).font(.callout.weight(.medium))
                    Spacer()
                    if id != .scenes { Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded.wrappedValue == id ? 90 : 0)) }
                }.padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if expanded.wrappedValue == id {
                VStack(alignment: .leading, spacing: 7) { content() }
                    .controlSize(.small).padding(.horizontal, 10).padding(.bottom, 10)
            }
        }.background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
    }
    private func scan(_ message: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(message).font(.caption).foregroundStyle(.secondary).fixedSize(
                horizontal: false, vertical: true)
            Spacer()
            Button("Scan", action: action)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Manage lights").font(.headline)
                Spacer()
                if !light.rig.lights.isEmpty {
                    Button("Done") { light.managing = false }.buttonStyle(.borderedProminent).controlSize(
                        .small)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    if !light.rig.lights.isEmpty {
                        Button {
                            withAnimation { showLights.wrappedValue.toggle() }
                        } label: {
                            HStack {
                                Text("My lights").font(.subheadline.weight(.semibold))
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption2.bold())
                                    .rotationEffect(.degrees(showLights.wrappedValue ? 90 : 0))
                            }.contentShape(Rectangle()).foregroundStyle(.secondary)
                        }.buttonStyle(.plain).padding(.horizontal, 5)
                        if showLights.wrappedValue {
                            VStack(spacing: 0) {
                                ForEach(light.rig.lights) { f in row(f) }
                            }.coordinateSpace(name: "managedLights")
                            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                    Text("Add or pair").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.leading, 5).padding(.top, 5)
                    section(.mesh, "amaran", "sun.max.fill", .orange) { MeshSetup(light: light) }
                    if combined {
                        section(.tube, "NEEWER", "lightbulb.fill", .purple) {
                            let ids = light.nearby.keys.sorted().filter { !$0.hasPrefix("mesh:") }
                            if ids.isEmpty {
                                Text(
                                    light.radioStatus.isEmpty
                                        ? "Looking for nearby TL60s…" : light.radioStatus
                                )
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(ids, id: \.self) { id in
                                HStack {
                                    Text(light.nearby[id] ?? "TL60").lineLimit(1)
                                    Text(String(id.suffix(4))).font(.caption)
                                    Spacer()
                                    Button("Add") { light.add(id) }
                                }
                            }
                        }
                        section(.govee, "Govee", "wifi", .blue) {
                            scan(light.goveeStatus) { light.govee.scan() }
                            Text("Turn on LAN Control in Govee Home.").font(.caption).foregroundStyle(
                                .secondary)
                            ForEach(light.goveeNearby.keys.sorted(), id: \.self) { id in
                                HStack {
                                    Text(light.goveeNearby[id] ?? "Govee").lineLimit(1)
                                    Spacer()
                                    Button("Add") { light.add(id) }
                                }
                            }
                        }
                        section(.leaf, "Nanoleaf", "leaf.fill", .green) {
                            scan(light.leafStatus) { light.leaf.scan() }
                            ForEach(light.leafNearby.keys.sorted(), id: \.self) { id in
                                HStack {
                                    Text(light.leafNearby[id] ?? "Nanoleaf").lineLimit(1)
                                    Spacer()
                                    Button(light.leafPairing == id ? "Pairing…" : "Pair") {
                                        light.leaf.pair(id)
                                    }
                                    .disabled(light.leafPairing != nil)
                                }
                            }
                        }
                    }
                    Divider().padding(.vertical, 3)
                    if combined {
                        section(.access, "App permissions", "checkmark.shield", .indigo) {
                            Text(light.bluetoothAccess).font(.caption)
                            scan(light.lanCheck) { light.checkAccess() }
                            Text("Nanoleaf pairing requires separate approval on the light.")
                                .font(.caption).foregroundStyle(.secondary)
                            Button("Privacy & Security…") {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!)
                            }
                        }
                    }
                    section(.scenes, "Scenes", "square.stack.3d.up.fill", .teal) {
                        Button("New LightStudio Scene…") { SceneWindow.shared.open(light) }
                        ForEach(light.rig.snapshots) { item in sceneRow(item) }
                    }
                }.padding(.vertical, 3)
            }.frame(height: 390)
        }
    }
}
