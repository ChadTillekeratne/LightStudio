import Foundation

@main struct Tests {
    static func main() {
        let address: [UInt8] = [1, 2, 3, 4, 5, 6]
        precondition(Array(Command.power(true).packet()) == [120, 129, 1, 1, 251])
        precondition(Array(Command.power(false).packet()) == [120, 129, 1, 2, 252])
        precondition(
            Array(Command.power(true).packet(address: address).dropLast()) == [
                120, 141, 8, 1, 2, 3, 4, 5, 6, 129, 1,
            ])
        precondition(
            Array(Command.light(Look()).packet(address: address).dropLast()) == [
                120, 144, 11, 1, 2, 3, 4, 5, 6, 135, 25, 45, 50, 4,
            ])
        precondition(
            Array(Command.light(Look(rgb: true, hue: 300)).packet(address: address).dropLast()) == [
                120, 143, 11, 1, 2, 3, 4, 5, 6, 134, 44, 1, 100, 25,
            ])
        for a in [[], address] {
            for rgb in [false, true] {
                for b in [0.0, 100.0] {
                    for temp in [2500.0, 10000.0] {
                        let l = Look(
                            rgb: rgb, brightness: b, temp: temp, hue: 360, saturation: 100, tint: -50)
                        let p = Command.light(l).packet(address: a)
                        precondition(p.count == Int(p[2]) + 4 && p.last == p.dropLast().reduce(0, &+))
                    }
                }
            }
        }
        let old = Data(#"{"brightness":40,"hue":210,"rgb":true,"saturation":100,"temp":5600,"tint":0}"#.utf8)
        let prior = try! JSONDecoder().decode(Look.self, from: old)
        precondition(prior.scene == nil)
        let lengths = [3, 4, 4, 5, 5, 4, 5, 4, 5, 3, 6, 6, 4, 7, 5, 4, 3]
        for id in 1...17 {
            var look = prior
            look.scene = Scene(id: id)
            let data = Command.light(look).packet(address: address)
            precondition(data[1] == 0x91 && data[9] == 0x8b && data[10] == id)
            precondition(data[2] == lengths[id - 1] + 8 && data.count == Int(data[2]) + 4)
            precondition(data.last == data.dropLast().reduce(0, &+))
            precondition(Command.light(look).packet().isEmpty)
            let saved = try! JSONEncoder().encode(look)
            let restored = try! JSONDecoder().decode(Look.self, from: saved)
            precondition(look == restored)
        }
        let loop = Command.light(Look(scene: Scene())).packet(address: address)
        precondition(Array(loop.dropFirst(10).dropLast()) == [12, 25, 0, 0, 104, 1, 2])
        for h in 0..<360 {
            for sat in [5.0, 25, 50, 75, 100] {
                let point = WheelGeometry.point(hue: Double(h), saturation: sat, radius: 75)
                let result = WheelGeometry.select(point, radius: 75, previousHue: 0)
                precondition(result.hue == Double(h) && result.saturation == sat)
            }
        }
        precondition(WheelGeometry.select(CGPoint(x: 75, y: 75), radius: 75, previousHue: 210) == (210, 0))
        precondition(WheelGeometry.select(CGPoint(x: 75, y: -20), radius: 75, previousHue: 0) == (270, 100))
        print("NEEWER commands and color wheel passed")
    }
}
