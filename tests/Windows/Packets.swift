import Foundation
@main struct Packets {
    static func main() {
        for address: [UInt8] in [[], [1,2,3,4,5,6]] {
            func emit(_ cmd: Command) {
                print(cmd.packet(address: address).map { String(format: "%02X", $0) }.joined())
            }
            emit(.power(true))
            emit(.power(false))
            emit(.light(Look()))
            emit(.light(Look(rgb: true, hue: 300)))
            if !address.isEmpty {
                for id in 1...17 { emit(.light(Look(scene: Scene(id: id)))) }
            }
        }
    }
}
