import AppKit
import SwiftUI

extension Look {
    var tileColor: Color {
        if rgb { return Color(hue: hue / 360, saturation: saturation / 100, brightness: 1) }
        return temp < 4000 ? .orange : temp < 6000 ? .yellow : .cyan
    }
}
struct Panel: View {
    @AppStorage(PanelSection.key) private var savedOrder = ""
    @AppStorage("panel.lightStudioScenes.expanded") private var scenesExpanded = true
    @AppStorage("panel.devices.expanded") private var devicesExpanded = true

    private func heading(_ section: PanelSection, _ icon: String, _ expanded: Binding<Bool>)
        -> some View
    {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { expanded.wrappedValue.toggle() }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "chevron.right").font(.caption2.bold())
                    .rotationEffect(.degrees(expanded.wrappedValue ? 90 : 0))
                Image(systemName: icon).foregroundStyle(Color.accentColor)
                PanelTitle(section: section)
                Spacer()
            }.frame(height: 22).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(expanded.wrappedValue ? "Expanded" : "Collapsed")
    }

    @ObservedObject var light: Controller
    func slider(
        _ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double,
        _ unit: String
    ) -> some View {
        VStack(spacing: 3) {
            HStack {
                Text(title)
                Spacer()
                Text(String(Int(value.wrappedValue)) + unit).bold().monospacedDigit()
            }
            Slider(value: value, in: range, step: step) { active in
                light.adjusting = active
                if !active { light.send(.light(light.look)) }
            }
            .tint(light.look.tileColor).accessibilityLabel(title)
        }
    }
    var body: some View {
        VStack(spacing: 13) {
            if light.managing || light.rig.lights.isEmpty {
                Lights(light: light)
            } else {
                let sections = PanelSection.order(savedOrder)
                ForEach(sections, id: \.self) { section in
                    if section != sections.first { Divider() }
                    switch section {
                    case .scenes:
                        PanelHeader(section: .scenes) {
                            heading(.scenes, "square.stack.3d.up", $scenesExpanded)
                            Button {
                                SceneWindow.shared.open(light)
                            } label: {
                                Label("New", systemImage: "plus")
                            }.buttonStyle(.link).help("New LightStudio Scene")
                        }
                        if scenesExpanded { StudioSceneList(light: light) }
                    case .devices:
                        PanelHeader(section: .devices) {
                            heading(.devices, "lightbulb.2", $devicesExpanded)
                            Button {
                                light.managing = true
                            } label: {
                                Label("Manage", systemImage: "slider.horizontal.3")
                            }.buttonStyle(.link).help("Manage lights and scenes")
                        }
                        if devicesExpanded { deviceControls }
                    }
                }
            }
            Divider()
            footer
        }.padding(17).frame(width: 350)
    }
    private var deviceControls: some View {
        VStack(spacing: 12) {
            LightSelector(light: light)
            VStack(spacing: 12) {
                if !light.whiteOnly {
                    Picker(
                        "Mode",
                        selection: Binding(
                            get: {
                                light.showingLeafScenes && light.singleLeaf != nil
                                    ? 3 : light.look.scene != nil ? 2 : (light.look.rgb ? 1 : 0)
                            },
                            set: light.selectMode)
                    ) {
                        Text("White").tag(0)
                        Text("RGB color").tag(1)
                        if light.includesTube { Text("Effects").tag(2) }
                        if light.singleLeaf != nil { Text("Nanoleaf Scenes").tag(3) }
                    }.pickerStyle(.segmented).labelsHidden()
                    if light.look.scene != nil
                        && (light.includesMesh || light.includesGovee || light.includesLeaf)
                    {
                        Text("Effects apply to TL60 lights only.").font(.caption).foregroundStyle(
                            .secondary)
                    } else if light.includesMesh && light.look.rgb {
                        Text("RGB skips amaran lights.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if light.showingLeafScenes, let id = light.singleLeaf {
                    LeafScenes(light: light, id: id)
                } else if let scene = light.look.scene {
                    Effects(
                        light: light,
                        scene: Binding(get: { light.look.scene ?? scene }, set: { light.look.scene = $0 })
                    )
                } else {
                    slider("Brightness", $light.look.brightness, 0...100, 1, "%")
                    if light.look.rgb {
                        HStack(spacing: 16) {
                            ColorWheel(look: $light.look) { light.send(.light($0)) }
                                .padding(8)
                            VStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(light.look.tileColor)
                                    .frame(height: 24)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7).stroke(.primary.opacity(0.15)))
                                slider("Hue", $light.look.hue, 0...360, 1, "°")
                                slider("Saturation", $light.look.saturation, 0...100, 1, "%")
                            }
                        }
                    } else {
                        slider(
                            "Temperature", $light.look.temp,
                            light.whiteRange, 100, " K")
                        if !light.includesMesh && !light.includesGovee && !light.includesLeaf {
                            slider("Green / magenta", $light.look.tint, -50...50, 1, "")
                        }
                    }
                    Button("Apply settings") { light.send(.light(light.look)) }
                        .frame(maxWidth: .infinity).disabled(!light.ready)
                }
            }
            Divider()
            PresetBrowser(light: light)
        }
    }
    private var footer: some View {
        HStack {
            Button("Reconnect") { light.retry() }
            if combined {
                Spacer()
                LoginControl()
            }
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
        }.buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
    }
}

@main enum EntryPoint {
    @MainActor static func main() {
        if combined, CommandLine.arguments.count == 2,
            ["--login-on", "--login-off", "--login-status"].contains(CommandLine.arguments[1])
        {
            let setting = LoginSetting()
            let option = CommandLine.arguments[1]
            if option != "--login-status" { setting.set(option == "--login-on") }
            if let error = setting.failure {
                print(error)
                exit(1)
            }
            if setting.status == .requiresApproval {
                print("Approval required")
                exit(2)
            }
            print(setting.status == .enabled ? "Enabled" : "Disabled")
            return
        }
        LightStudio.main()
    }
}

struct LightStudio: App {
    @StateObject private var controller = Controller()
    var body: some SwiftUI.Scene {
        MenuBarExtra {
            Panel(light: controller)
        } label: {
            Label(
                combined ? "LightStudio" : "Amaran Mini",
                systemImage: combined ? "lightbulb.max.fill" : (controller.ready ? "sun.max.fill" : "sun.max")
            )
        }.menuBarExtraStyle(.window)
    }
}
