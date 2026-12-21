import AppKit
import SwiftUI

extension Look {
    var tileColor: Color {
        if rgb { return Color(hue: hue / 360, saturation: saturation / 100, brightness: 1) }
        return temp < 4000 ? .orange : temp < 6000 ? .yellow : .cyan
    }
}
struct Panel: View {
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
                LightSelector(light: light)
                VStack(spacing: 12) {
                    if !light.whiteOnly {
                        Picker(
                            "Mode",
                            selection: Binding(
                                get: { light.look.scene != nil ? 2 : (light.look.rgb ? 1 : 0) },
                                set: light.selectMode)
                        ) {
                            Text("White").tag(0)
                            Text("RGB color").tag(1)
                            Text("Effects").tag(2)
                        }.pickerStyle(.segmented).labelsHidden()
                        if light.includesMesh && (light.look.rgb || light.look.scene != nil) {
                            Text("RGB and effects apply to TL60 lights only.").font(.caption).foregroundStyle(
                                .secondary)
                        }
                    }
                    if let scene = light.look.scene {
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
                                light.includesMesh ? 2700...6500 : 2500...10000, 100, " K")
                            if !light.includesMesh {
                                slider("Green / magenta", $light.look.tint, -50...50, 1, "")
                            }
                        }
                        Button("Apply settings") { light.send(.light(light.look)) }
                            .frame(maxWidth: .infinity).disabled(!light.ready)
                    }
                    Divider()
                    PresetBrowser(light: light)
                }
            }
            Divider()
            HStack {
                Button("Reconnect") { light.retry() }
                if combined {
                    Spacer()
                    LoginControl()
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }.buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
        }.padding(17).frame(width: 350)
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
            if let error = setting.failure { print(error); exit(1) }
            if setting.status == .requiresApproval { print("Approval required"); exit(2) }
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
