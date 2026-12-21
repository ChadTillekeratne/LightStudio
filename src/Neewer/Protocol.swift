import Foundation

struct Look: Codable, Equatable {
    var rgb = false
    var brightness = 25.0
    var temp = 4500.0
    var hue = 210.0
    var saturation = 100.0
    var tint = 0.0
    var scene: Scene?
}

enum Command {
    case power(Bool)
    case light(Look)
    func packet(address: [UInt8] = []) -> Data {
        let extended = address.count == 6
        var tag: UInt8
        var payload: [UInt8]
        switch self {
        case .power(let on):
            tag = 0x81
            payload = [on ? 1 : 2]
        case .light(let l):
            if let scene = l.scene {
                guard extended else { return Data() }
                tag = 0x8b
                payload = scene.payload(l)
            } else if l.rgb {
                tag = 0x86
                let h = Int(l.hue.rounded())
                payload = [
                    UInt8(h & 255), UInt8(h >> 8), UInt8(l.saturation.rounded()),
                    UInt8(l.brightness.rounded()),
                ]
            } else {
                tag = 0x87
                payload = [
                    UInt8(l.brightness.rounded()), UInt8((l.temp / 100).rounded()), UInt8(l.tint + 50),
                ]
                payload += extended ? [4] : [0, 0]
            }
        }
        if extended {
            payload = address + [tag] + payload
            tag = tag == 0x8b ? 0x91 : tag == 0x81 ? 0x8d : (tag == 0x86 ? 0x8f : 0x90)
        }
        var data = Data([0x78, tag, UInt8(payload.count)] + payload)
        data.append(data.reduce(0, &+))
        return data
    }
}

struct Scene: Codable, Equatable {
    static let names = [
        "Lightning", "Paparazzi", "Faulty bulb", "Explosion", "Welding",
        "White flash", "Color flash", "White pulse", "Color pulse", "Police car",
        "Candlelight", "Hue loop", "White loop", "Intensity loop", "TV screen", "Fireworks", "Party",
    ]
    var id = 12
    var speed = 2.0
    var sparks = 4.0
    var low = 0.0
    var startHue = 0.0
    var endHue = 360.0
    var warm = 2700.0
    var cool = 6500.0
    var palette = 0
    var colorLoop = false
    var name: String { Self.names[id - 1] }
    var range: Bool { [5, 11, 14, 15].contains(id) }
    var palettes: [String] {
        if id == 10 { return ["Red", "Blue", "Red + blue", "White + blue", "Red + blue + white"] }
        if id == 16 || id == 17 { return ["Single color", "Multicolor", "Mixed"] }
        return []
    }
    func payload(_ l: Look) -> [UInt8] {
        func hue(_ n: Double) -> [UInt8] {
            let h = Int(n.rounded())
            return [UInt8(h & 255), UInt8(h >> 8)]
        }
        let b = UInt8(l.brightness)
        let t = UInt8(l.temp / 100)
        let g = UInt8(l.tint + 50)
        let m = UInt8(min(low, l.brightness))
        let s = UInt8(speed)
        let k = UInt8(sparks)
        let p = UInt8(palette)
        var fields: [UInt8]
        switch id {
        case 1: fields = [b, t, s]
        case 2, 3, 6, 8: fields = [b, t, g, s]
        case 4: fields = [b, t, g, s, k]
        case 5, 15: fields = [m, b, t, g, s]
        case 7, 9: fields = [b] + hue(l.hue) + [UInt8(l.saturation), s]
        case 10, 17: fields = [b, p, s]
        case 11: fields = [m, b, t, g, s, k]
        case 12: fields = [b] + hue(min(startHue, endHue)) + hue(max(startHue, endHue)) + [s]
        case 13: fields = [b, UInt8(min(warm, cool) / 100), UInt8(max(warm, cool) / 100), s]
        case 14: fields = colorLoop ? [1, m, b] + hue(l.hue) + [0, s] : [0, m, b, 0, 0, t, s]
        case 16: fields = [b, p, s, k]
        default: preconditionFailure("Invalid scene")
        }
        return [UInt8(id)] + fields
    }
}
