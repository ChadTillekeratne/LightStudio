import SwiftUI

struct PresetBrowser: View {
    @ObservedObject var light: Controller
    private var sections: [Shelf] {
        light.presets.visible(for: Set(light.selected.map(\.id)), editing: light.editing)
    }
    private var name: String { light.sectionName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var height: CGFloat {
        let total = sections.reduce(0) { sum, s in
            sum + (s.unsectioned ? 0 : 35) + (s.collapsed ? 0 : max(36, ((s.tiles.count + 2) / 3) * 89))
        }
        return CGFloat(min(light.showingLeafScenes ? 124 : 193, total))
    }
    func drop(_ items: [String], _ section: UUID, _ tile: UUID? = nil) -> Bool {
        light.dropTarget = nil
        guard let text = items.first, text.hasPrefix("lightstudio/"),
            let id = UUID(uuidString: String(text.dropFirst("lightstudio/".count)))
        else { return false }
        let moved = withAnimation(.easeInOut(duration: 0.16)) {
            light.presets.move(id, to: section, tile: tile)
        }
        if moved { light.store() }
        return moved
    }
    func highlight(_ id: UUID, _ active: Bool) {
        if active { light.dropTarget = id } else if light.dropTarget == id { light.dropTarget = nil }
    }
    func begin(_ s: Shelf? = nil) {
        if light.naming { finish() }
        light.renameID = s?.id
        light.sectionName = s?.title ?? ""
        light.naming = true
    }
    func finish() {
        guard !name.isEmpty else {
            light.naming = false
            return
        }
        if let id = light.renameID { light.presets.rename(id, to: name) } else { light.presets.create(name) }
        light.naming = false
        light.store()
    }
    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                Button {
                    withAnimation { expanded.toggle() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.right").font(.caption2.bold())
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                        Text("Device Presets").font(.callout.bold()).lineLimit(1).frame(height: 22)
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityValue(expanded ? "Expanded" : "Collapsed")
                if expanded {
                    if light.editing {
                        Button("Add Section") { begin() }.buttonStyle(.link)
                    }
                    Button(light.editing ? "Done" : "Edit") {
                        if light.naming { finish() }
                        light.editing.toggle()
                    }.buttonStyle(.link)
                    if !light.editing && (!light.showingLeafScenes || light.currentNativeScene != nil) {
                        if light.presets.shelves.count == 1 {
                            Button("+ Add current") {
                                light.addPreset()
                            }
                        } else {
                            Menu("+ Add current") {
                                ForEach(light.presets.shelves) { s in
                                    Button(s.menuTitle) {
                                        light.addPreset(to: s.id)
                                    }
                                }
                            }.fixedSize()
                        }
                    }
                }
            }
            if expanded { browserContents }
        }
    }
    @AppStorage("panel.presets.expanded") private var expanded = true
    private var browserContents: some View {
        VStack(spacing: 7) {
            if sections.isEmpty {
                Text(
                    light.showingLeafScenes
                        ? "Right-click a scene to save a preset."
                        : "Use + Add current to save a preset for the selected light."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
            if light.naming && light.editing && light.renameID == nil {
                HStack {
                    TextField("Section name", text: $light.sectionName).onSubmit { finish() }
                    Button("Cancel") { light.naming = false }.buttonStyle(.link)
                    Button("Add") { finish() }.disabled(name.isEmpty)
                }
            }
            if !light.editing && (!light.showingLeafScenes || light.currentNativeScene != nil)
                && light.presets.changed(light.look, nanoleaf: light.currentNativeScene)
            {
                HStack {
                    Text("Preset edited").foregroundStyle(.secondary)
                    Spacer()
                    Button("Save changes") {
                        light.presets.update(light.look, nanoleaf: light.currentNativeScene)
                        light.store()
                    }.buttonStyle(.borderedProminent).disabled(!light.canUpdatePreset)
                        .help("All assigned lights must support the new settings.")
                }
            }
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(sections) { s in
                            VStack(spacing: 5) {
                                if !s.unsectioned { header(s) }
                                if !s.collapsed {
                                    if s.tiles.isEmpty {
                                        Text(
                                            light.editing
                                                ? (s.unsectioned
                                                    ? "Drop here for no section" : "Drop presets here")
                                                : "Use + Add current to save this light’s settings."
                                        ).font(.caption).foregroundStyle(.secondary)
                                            .frame(maxWidth: .infinity, minHeight: 30)
                                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                                            .dropDestination(for: String.self) { items, _ in
                                                drop(items, s.id)
                                            } isTargeted: {
                                                highlight(s.id, $0)
                                            }
                                    } else {
                                        LazyVGrid(
                                            columns: Array(repeating: GridItem(.flexible()), count: 3),
                                            spacing: 7
                                        ) {
                                            ForEach(s.tiles) { item in tile(item, s) }
                                        }
                                    }
                                }
                            }.id(s.id)
                        }
                    }
                }.frame(height: height).scrollBounceBehavior(.basedOnSize)
                    .onChange(of: sections.first?.id) { _, id in
                        if let id { scroll.scrollTo(id, anchor: .top) }
                    }
                    .onChange(of: light.presets.selected) { _, id in if let id { scroll.scrollTo(id) } }
            }
        }
    }
    @ViewBuilder func header(_ s: Shelf) -> some View {
        if light.naming && light.renameID == s.id {
            HStack(spacing: 5) {
                disclosure(s)
                InlineSectionTitle(
                    title: $light.sectionName,
                    save: {
                        if light.naming && light.renameID == s.id { finish() }
                    }, cancel: { light.naming = false })
            }
            .padding(.horizontal, 6).frame(height: 25)
            .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.accentColor))
        } else {
            sectionLabel(s)
        }
    }
    func disclosure(_ s: Shelf) -> some View {
        Button {
            light.presets.toggle(s.id)
            light.store()
        } label: {
            Image(systemName: s.collapsed ? "chevron.right" : "chevron.down")
                .font(.caption2.bold()).frame(width: 12, height: 23).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(s.collapsed ? "Expand section" : "Collapse section")
    }
    func sectionLabel(_ s: Shelf) -> some View {
        HStack(spacing: 5) {
            disclosure(s)
            Button {
                if light.editing {
                    begin(s)
                } else {
                    light.presets.toggle(s.id)
                    light.store()
                }
            } label: {
                Text(s.title).font(.callout.weight(.semibold)).lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 23, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .contextMenu {
            Button("Add current here") {
                light.addPreset(to: s.id)
            }
            Button("Rename section…") { begin(s) }
            if light.presets.shelves.count > 1 {
                Button("Remove section and keep presets") {
                    light.presets.dissolve(s.id)
                    light.store()
                }
            }
        }
        .padding(.horizontal, 6).frame(height: 25)
        .background(
            Color.accentColor.opacity(light.dropTarget == s.id ? 0.22 : 0.06),
            in: RoundedRectangle(cornerRadius: 7)
        )
        .draggable("lightstudio/" + s.id.uuidString)
        .dropDestination(for: String.self) { items, _ in
            drop(items, s.id)
        } isTargeted: {
            highlight(s.id, $0)
        }
        .help(
            light.editing
                ? "Click the section name to rename it"
                : "Click to expand or collapse, drag to reorder, or right-click for section options")
    }
    @ViewBuilder func assignment(_ item: Tile) -> some View {
        Text("Applies To")
        ForEach(light.rig.lights) { device in
            let enabled = item.deviceIDs?.contains(device.id) == true
            Toggle(
                device.name,
                isOn: Binding(
                    get: { light.presets.tile(item.id)?.deviceIDs?.contains(device.id) == true },
                    set: { light.setPresetTarget(item.id, device: device, enabled: $0) }
                )
            ).disabled(
                enabled
                    ? light.assigned(item).count == 1
                    : !light.supports(device, look: item.look, native: item.nanoleaf))
        }
    }
    func tile(_ item: Tile, _ section: Shelf) -> some View {
        let l = item.look
        let devices = light.assigned(item)
        let unavailable = devices.isEmpty
        let names = devices.map(\.name).joined(separator: ", ")
        let label = devices.count > 1 ? "\(devices.count) lights" : devices.first?.name ?? "Assign lights"
        let selected = light.presets.selected == item.id
        return VStack(spacing: 0) {
            Button {
                if light.editing {
                    light.presets.remove(item.id)
                    light.store()
                } else if !unavailable {
                    light.recallPreset(item.id)
                }
            } label: {
                VStack(spacing: 4) {
                    if light.editing {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                    } else if let name = item.nanoleaf, let id = light.singleLeaf,
                        let palette = light.leafPalettes[id]?[name], !palette.isEmpty
                    {
                        Capsule().fill(
                            LinearGradient(
                                colors: palette.map(Color.init(nanoleafRGB:)),
                                startPoint: .leading, endPoint: .trailing)
                        ).frame(width: 48, height: 7)
                    } else if l.scene != nil || item.nanoleaf != nil {
                        Image(systemName: "sparkles").foregroundStyle(.purple)
                    } else {
                        Capsule().fill(l.tileColor).frame(width: 40, height: 7)
                    }
                    Text(String(Int(l.brightness)) + "%").bold()
                    Text(
                        item.nanoleaf ?? l.scene?.name
                            ?? (l.rgb
                                ? String(Int(l.hue)) + "° · " + String(Int(l.saturation)) + "%"
                                : String(Int(l.temp)) + " K")
                    ).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                }.frame(maxWidth: .infinity, minHeight: 58)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).help(light.editing ? "Remove preset" : "Apply to " + names)
            Menu {
                assignment(item)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "lightbulb.2")
                    Text(label).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "chevron.down").font(.system(size: 8))
                }.font(.caption2).padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 20)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden)
                .help("Applies to: " + names)
        }.padding(.bottom, 3).background(
            .quaternary, in: RoundedRectangle(cornerRadius: 10)
        )
        .opacity(!light.editing && unavailable ? 0.45 : 1)
        .overlay {
            if light.dropTarget == item.id || (!light.editing && selected) {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .draggable("lightstudio/" + item.id.uuidString)
        .dropDestination(for: String.self) { items, _ in
            drop(items, section.id, item.id)
        } isTargeted: {
            highlight(item.id, $0)
        }
        .contextMenu {
            Menu("Applies To") { assignment(item) }
            ForEach(light.presets.shelves.filter { $0.id != section.id }) { s in
                Button(s.unsectioned ? "Remove from section" : "Move to " + s.title) {
                    _ = drop(["lightstudio/" + item.id.uuidString], s.id)
                }
            }
        }
    }
}

private struct InlineSectionTitle: View {
    @Binding var title: String
    let save: () -> Void
    let cancel: () -> Void
    private var focus = SwiftUI.FocusState<Bool>()
    var body: some View {
        TextField("Section name", text: $title)
            .textFieldStyle(.plain)
            .font(.callout.weight(.semibold))
            .focused(focus.projectedValue)
            .onAppear { focus.wrappedValue = true }
            .onSubmit(save)
            .onExitCommand(perform: cancel)
            .onChange(of: focus.wrappedValue) { _, active in if !active { save() } }
    }
}
