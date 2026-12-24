import SwiftUI

extension Color {
    init(nanoleafRGB rgb: UInt32) {
        self.init(
            red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255)
    }
}

struct LeafScenes: View {
    @ObservedObject var light: Controller
    let id: String

    var body: some View {
        let names = light.leafScenes[id] ?? []
        let active = light.powers[id] == true ? light.leafPlaying[id] : nil
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Brightness")
                Spacer()
                Text("\(Int(light.look.brightness))%").monospacedDigit().bold()
            }
            Slider(value: $light.look.brightness, in: 0...100, step: 1) { changing in
                light.adjusting = changing
                if !changing { light.leaf.brightness(light.look.brightness, id: id) }
            }.accessibilityLabel("Scene brightness")
            Divider()
            HStack {
                Label(active ?? "Nanoleaf Scenes", systemImage: "sparkles")
                    .font(.headline).lineLimit(1)
                Spacer()
                if light.leafLoading.contains(id) { ProgressView().controlSize(.small) }
                Button {
                    light.leaf.loadScenes(id)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }.buttonStyle(.plain).help("Refresh scenes from light")
            }
            if let error = light.leafSceneErrors[id] {
                Text(error).font(.caption).foregroundStyle(.secondary)
            } else if !light.ready {
                Text("Waiting for Nanoleaf…").font(.caption)
            } else if names.isEmpty && !light.leafLoading.contains(id) {
                Text("Save scenes to this light in Nanoleaf, then refresh.").font(.caption)
            }
            if !names.isEmpty {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                        ForEach(names, id: \.self) { name in
                            Button {
                                light.leaf.effect(name, id: id)
                            } label: {
                                HStack(spacing: 6) {
                                    if let palette = light.leafPalettes[id]?[name], !palette.isEmpty {
                                        Capsule()
                                            .fill(
                                                LinearGradient(
                                                    colors: palette.map(Color.init(nanoleafRGB:)),
                                                    startPoint: .top, endPoint: .bottom)
                                            )
                                            .overlay(Capsule().strokeBorder(.primary.opacity(0.15)))
                                            .frame(width: 11, height: 30)
                                            .accessibilityHidden(true)
                                    }
                                    Text(name).font(.callout.weight(.medium)).lineLimit(2)
                                    Spacer(minLength: 0)
                                    if active == name {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.caption).foregroundStyle(Color.accentColor)
                                    }
                                }.padding(.horizontal, 9).frame(height: 46)
                                    .background(
                                        active == name
                                            ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: 9)
                                    )
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).help(name)
                                .contextMenu {
                                    if light.presets.shelves.count == 1 {
                                        Button("Save as Device Preset") { light.addPreset(scene: name) }
                                    } else {
                                        Menu("Save as Device Preset") {
                                            ForEach(light.presets.shelves) { shelf in
                                                Button(shelf.menuTitle) {
                                                    light.addPreset(to: shelf.id, scene: name)
                                                }
                                            }
                                        }
                                    }
                                }
                        }
                    }
                }.frame(height: min(159, CGFloat((names.count + 1) / 2) * 53))
            }
            Text("Some scenes flash. Apply White or RGB to stop a scene.").font(.caption).foregroundStyle(
                .secondary)
        }.disabled(!light.ready)
    }
}
