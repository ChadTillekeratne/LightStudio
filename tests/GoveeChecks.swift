import Darwin
import Foundation

@main struct GoveeChecks {
    static func listen(_ port: UInt16) -> Int32 {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        precondition(result == 0, "Loopback test port unavailable")
        return fd
    }
    static func reply(_ fd: Int32, _ data: Data) {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(44002).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let n = withUnsafePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { dest in
                data.withUnsafeBytes {
                    sendto(fd, $0.baseAddress, $0.count, 0, dest, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        precondition(n == data.count)
    }
    static func read(_ fd: Int32, _ cmd: String) -> [String: Any] {
        var bytes = [UInt8](repeating: 0, count: 2048)
        var poller = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        _ = poll(&poller, 1, 1000)
        let n = recv(fd, &bytes, bytes.count, MSG_DONTWAIT)
        precondition(n > 0, "Missing packet: " + cmd)
        let packet = try! JSONSerialization.jsonObject(with: Data(bytes.prefix(n))) as! [String: Any]
        let msg = packet["msg"] as! [String: Any]
        precondition(msg["cmd"] as? String == cmd)
        return msg["data"] as! [String: Any]
    }
    @MainActor static func main() async throws {
        let suite = "LightStudio.Tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = Controller(testDefaults: defaults)
        let scan = listen(4001)
        let light = listen(4003)
        defer {
            close(scan)
            close(light)
        }
        let lan = GoveeLAN(controller, discoveryHost: "127.0.0.1", replyPort: 44002)
        controller.govee = lan
        lan.scan()
        precondition(read(scan, "scan")["account_topic"] as? String == "reserve")
        let device = GoveeProtocol.packet(
            "scan", ["device": "01:02:03:04:05:06:07:08", "ip": "127.0.0.1", "sku": "H6008"])
        precondition(GoveeProtocol.decode(device, from: "192.0.2.5") == nil)
        reply(scan, device)
        try await Task.sleep(for: .milliseconds(120))
        let id = controller.goveeNearby.keys.first!
        controller.add(id)
        _ = read(light, "devStatus")
        reply(
            light,
            GoveeProtocol.packet("devStatus", ["onOff": 0, "brightness": 45, "colorTemInKelvin": 3000]))
        try await Task.sleep(for: .milliseconds(120))
        precondition(controller.ready && controller.look.temp == 3000 && controller.on == false)
        let green = Look(rgb: true, brightness: 60, hue: 120)
        controller.applyPreset(green, to: controller.selected)
        precondition(read(light, "turn")["value"] as? Int == 1)
        try await Task.sleep(for: .milliseconds(650))
        let color = read(light, "colorwc")
        precondition(color["color"] as? [String: Int] == ["r": 0, "g": 255, "b": 0])
        precondition(color["colorTemInKelvin"] as? Int == 0)
        precondition(read(light, "brightness")["value"] as? Int == 60)
        controller.recall(Snapshot(name: "Blue", looks: [id: Look(rgb: true, brightness: 33, hue: 240)]))
        precondition(read(light, "colorwc")["color"] as? [String: Int] == ["r": 0, "g": 0, "b": 255])
        try await Task.sleep(for: .milliseconds(250))
        precondition(read(light, "brightness")["value"] as? Int == 33)
        controller.send(.light(Look(temp: 4000)))
        precondition(read(light, "colorwc")["colorTemInKelvin"] as? Int == 4000)
        controller.send(.power(false))
        precondition(read(light, "turn")["value"] as? Int == 0)
        let fx = Look(scene: Scene())
        precondition(
            Studio.presetAction(fx, for: controller.selected[0], power: true, infinity: true) == .skip)
        precondition(GoveeProtocol.packets(.light(fx)).isEmpty)
        controller.forget(id)
        precondition(!controller.ready && controller.rig.lights.isEmpty)
        print(
            "Govee UDP discovery, add, live status, RGB preset, white, power, effects filtering and forget passed"
        )
    }
}
