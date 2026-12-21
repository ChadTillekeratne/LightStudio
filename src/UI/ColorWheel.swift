import SwiftUI

enum WheelGeometry {
    static func point(hue: Double, saturation: Double, radius: Double) -> CGPoint {
        let angle = hue * .pi / 180
        let distance = radius * saturation / 100
        return CGPoint(x: radius + distance * cos(angle), y: radius + distance * sin(angle))
    }

    static func select(_ point: CGPoint, radius: Double, previousHue: Double) -> (
        hue: Double, saturation: Double
    ) {
        let x = point.x - radius
        let y = point.y - radius
        let distance = hypot(x, y)
        if distance <= 3 { return (previousHue, 0) }
        let degrees = atan2(y, x) * 180 / .pi
        return (
            (degrees < 0 ? degrees + 360 : degrees).rounded(), min(100, (distance / radius * 100).rounded())
        )
    }
}

struct ColorWheel: View {
    @Binding var look: Look
    let apply: (Look) -> Void
    private let radius = 75.0
    private static let spectrum = (0...12).map { Color(hue: Double($0) / 12, saturation: 1, brightness: 1) }

    private func update(_ point: CGPoint) -> Look {
        let selection = WheelGeometry.select(point, radius: radius, previousHue: look.hue)
        var next = look
        next.hue = selection.hue
        next.saturation = selection.saturation
        look = next
        return next
    }

    var body: some View {
        Circle()
            .fill(AngularGradient(colors: Self.spectrum, center: .center))
            .overlay(
                Circle().fill(
                    RadialGradient(
                        colors: [.white, .white.opacity(0)], center: .center, startRadius: 0,
                        endRadius: radius))
            )
            .frame(width: radius * 2, height: radius * 2)
            .overlay {
                Circle().stroke(.white, lineWidth: 3)
                    .background(Circle().stroke(.black.opacity(0.65), lineWidth: 5))
                    .frame(width: 13, height: 13)
                    .position(WheelGeometry.point(hue: look.hue, saturation: look.saturation, radius: radius))
                    .allowsHitTesting(false)
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ = update($0.location) }
                    .onEnded { apply(update($0.location)) }
            )
            .help("Drag to select a color. Move toward the center for less saturation. Release to apply.")
            .accessibilityLabel("Color wheel")
            .accessibilityValue("Hue \(Int(look.hue)) degrees, saturation \(Int(look.saturation)) percent")
    }
}
