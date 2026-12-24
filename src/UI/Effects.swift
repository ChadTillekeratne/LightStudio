import SwiftUI

struct EffectParameters: View {
    @Binding var look: Look
    @Binding var scene: Scene
    func adjust(
        _ text: String, _ value: Binding<Double>, _ limits: ClosedRange<Double>, _ unit: String = "",
        _ step: Double = 1
    ) -> some View {
        HStack(spacing: 6) {
            Text(text).frame(width: 90, alignment: .leading)
            Slider(value: value, in: limits, step: step).labelsHidden().accessibilityLabel(text)
            Text(String(Int(value.wrappedValue)) + unit).monospacedDigit().frame(
                width: 64, alignment: .trailing)
        }.font(.callout)
    }
    @ViewBuilder var parameters: some View {
        if scene.range {
            adjust("Minimum", $scene.low, 0...100, "%")
                .onChange(of: scene.low) { _, n in if n > look.brightness { look.brightness = n }
                }
        }
        if scene.id == 14 {
            Picker("Light", selection: $scene.colorLoop) {
                Text("White").tag(false)
                Text("Color").tag(true)
            }.pickerStyle(.segmented)
        }
        if [1, 2, 3, 4, 5, 6, 8, 11, 15].contains(scene.id) || (scene.id == 14 && !scene.colorLoop) {
            adjust("Temperature", $look.temp, 2500...10000, " K", 100)
            if scene.id != 1 && scene.id != 14 { adjust("Tint", $look.tint, -50...50) }
        }
        if [7, 9].contains(scene.id) || (scene.id == 14 && scene.colorLoop) {
            adjust("Hue", $look.hue, 0...360, "°")
            if scene.id != 14 { adjust("Saturation", $look.saturation, 0...100, "%") }
        }
        if scene.id == 12 {
            adjust("First hue", $scene.startHue, 0...360, "°")
            adjust("Last hue", $scene.endHue, 0...360, "°")
            LinearGradient(
                colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], startPoint: .leading,
                endPoint: .trailing
            ).frame(height: 5).clipShape(Capsule())
        }
        if scene.id == 13 {
            adjust("Warm", $scene.warm, 2500...10000, " K", 100)
            adjust("Cool", $scene.cool, 2500...10000, " K", 100)
        }
        if !scene.palettes.isEmpty {
            Picker("Colors", selection: $scene.palette) {
                ForEach(Array(scene.palettes.enumerated()), id: \.offset) { index, name in
                    Text(name).tag(index)
                }
            }
        }
        if [4, 11, 16].contains(scene.id) { adjust("Sparks", $scene.sparks, 1...10) }
    }
    var body: some View {
        VStack(spacing: 9) {
            Picker(
                "Scene",
                selection: Binding(
                    get: { scene.id },
                    set: { id in
                        var next = scene
                        next.id = id
                        next.palette = id == 10 ? 2 : 0
                        scene = next
                    })
            ) {
                ForEach(1...Scene.names.count, id: \.self) { i in Text(Scene.names[i - 1]).tag(i) }
            }
            adjust(scene.range ? "Maximum" : "Brightness", $look.brightness, 0...100, "%")
                .onChange(of: look.brightness) { _, b in if scene.low > b { scene.low = b } }
            adjust("Speed", $scene.speed, 1...10)
            parameters
        }
    }
}
struct Effects: View {
    @ObservedObject var light: Controller
    @Binding var scene: Scene
    var body: some View {
        VStack(spacing: 9) {
            EffectParameters(look: $light.look, scene: $scene)
            if !light.canPlay {
                Text(
                    light.legacy
                        ? "Turn off Standard mode to use effects." : "Waiting for an Infinity connection."
                ).font(.caption)
            } else {
                Label("Some scenes use rapid flashes.", systemImage: "exclamationmark.triangle").font(
                    .caption
                ).foregroundStyle(.secondary)
            }
            HStack {
                Button {
                    light.send(.light(light.look))
                } label: {
                    Label(
                        light.activeScene == scene.name ? "Update effect" : "Start effect",
                        systemImage: "play.fill")
                }.buttonStyle(.borderedProminent).disabled(!light.canPlay)
                Button("Stop") { light.stopScene() }.disabled(!light.ready).help(
                    "Restore the last steady light settings")
            }
        }
    }
}
