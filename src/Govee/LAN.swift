import AppKit
import Darwin

enum GoveeProtocol {
    struct RGB: Decodable {
        let r, g, b: UInt8
        var color: NSColor {
            NSColor(calibratedRed: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, alpha: 1)
        }
    }
    struct Status: Decodable {
        let onOff, brightness: Int
        let color: RGB?
        let colorTemInKelvin: Int?
        func look(previous: Look) -> Look {
            var value = previous
            value.brightness = Double(brightness)
            value.scene = nil
            value.tint = 0
            if let temperature = colorTemInKelvin, temperature > 0 {
                value.temp = Double(temperature)
                value.rgb = false
            } else if let color {
                value.rgb = true
                value.hue = (color.color.hueComponent * 360).rounded()
                value.saturation = (color.color.saturationComponent * 100).rounded()
            }
            return value
        }
    }
    struct Device: Decodable {
        let device, sku: String
        let ip: String?
        var id: String { "govee:" + device.uppercased() }
        var name: String { "Govee " + sku + " · " + device.suffix(5).replacingOccurrences(of: ":", with: "") }
    }
    private struct Envelope<T: Decodable>: Decodable {
        struct Message: Decodable {
            let cmd: String
            let data: T
        }
        let msg: Message
    }
    enum Reply { case discovery(Device), status(Status) }
    static func decode(_ bytes: Data, from host: String) -> Reply? {
        let decoder = JSONDecoder()
        if let msg = try? decoder.decode(Envelope<Device>.self, from: bytes).msg, msg.cmd == "scan" {
            let d = msg.data
            guard d.ip == nil || d.ip == host, (4...64).contains(d.device.count),
                d.device.allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "-" }),
                (2...24).contains(d.sku.count), d.sku.hasPrefix("H"),
                d.sku.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" })
            else { return nil }
            return .discovery(d)
        }
        if let msg = try? decoder.decode(Envelope<Status>.self, from: bytes).msg, msg.cmd == "devStatus",
            (0...1).contains(msg.data.onOff), (0...100).contains(msg.data.brightness),
            (0...10000).contains(msg.data.colorTemInKelvin ?? 0)
        {
            return .status(msg.data)
        }
        return nil
    }
    static func packet(_ cmd: String, _ fields: [String: Any] = [:]) -> Data {
        try! JSONSerialization.data(withJSONObject: ["msg": ["cmd": cmd, "data": fields]])
    }
    static let scan = packet("scan", ["account_topic": "reserve"])
    static let status = packet("devStatus")
    static func packets(_ cmd: Command) -> [Data] {
        switch cmd {
        case .power(let on): return [packet("turn", ["value": on ? 1 : 0])]
        case .light(let l):
            guard l.scene == nil else { return [] }
            let rgb = NSColor(
                calibratedHue: l.hue / 360, saturation: l.saturation / 100, brightness: 1, alpha: 1)

            func channel(_ n: Double) -> Int { l.rgb ? Int((n * 255).rounded()) : 0 }
            let fields = [
                "r": channel(rgb.redComponent), "g": channel(rgb.greenComponent),
                "b": channel(rgb.blueComponent),
            ]
            return [
                packet(
                    "colorwc",
                    ["color": fields, "colorTemInKelvin": l.rgb ? 0 : Int(min(9000, max(2000, l.temp)))]),
                packet("brightness", ["value": Int(min(100, max(1, l.brightness.rounded())))]),
            ]
        }
    }
}

// Govee replies to a fixed port, independently of the sending socket's source port.
@MainActor final class GoveeLAN {
    weak var owner: Controller?
    private let discoveryHost: String
    private let replyPort: UInt16
    private var fd: Int32 = -1
    private var reader: DispatchSourceRead?
    private var hosts = [String: String]()
    private var seen = [String: Date]()
    private var responses = [String: Date]()
    private var lastScan = Date.distantPast
    private var commands = [String: Task<Void, Never>]()
    init(_ owner: Controller, discoveryHost: String = "239.255.255.250", replyPort: UInt16 = 4002) {
        self.owner = owner
        self.discoveryHost = discoveryHost
        self.replyPort = replyPort
    }
    deinit { reader?.cancel() }

    private func openSocket() -> Bool {
        if fd >= 0 { return true }
        let socketFD = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard socketFD >= 0 else { return false }
        var local = sockaddr_in()
        local.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        local.sin_family = sa_family_t(AF_INET)
        local.sin_port = replyPort.bigEndian
        let result = withUnsafePointer(to: &local) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(socketFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else {
            close(socketFD)
            return false
        }
        fd = socketFD
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in self?.receive() }
        source.setCancelHandler { close(socketFD) }
        reader = source
        source.resume()
        return true
    }
    private func receive() {
        var bytes = [UInt8](repeating: 0, count: 8192)
        var addr = sockaddr_in()
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let count = withUnsafeMutablePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                recvfrom(fd, &bytes, bytes.count, MSG_DONTWAIT, $0, &size)
            }
        }
        guard count > 0, count < bytes.count else { return }
        handle(Data(bytes.prefix(count)), host: String(cString: inet_ntoa(addr.sin_addr)))
    }
    func handle(_ data: Data, host: String) {
        guard let owner, let reply = GoveeProtocol.decode(data, from: host) else { return }
        switch reply {
        case .discovery(let device):
            guard Date().timeIntervalSince(lastScan) < 10,
                hosts.count < 256 || hosts[device.id] != nil else { return }
            let id = device.id
            for (old, address) in hosts where address == host && old != id { remove(old) }
            if hosts[id] != host {
                commands.removeValue(forKey: id)?.cancel()
                responses[id] = nil
                owner.connected.remove(id)
            }
            hosts[id] = host
            seen[id] = Date()
            if owner.rig.lights.contains(where: { $0.id == id }) {
                query(id)
            } else {
                owner.goveeNearby[id] = device.name
            }
            owner.goveeStatus = "Govee lights found on this network."
            owner.lanCheck = "Local Network · Govee discovery verified"
        case .status(let state):
            guard let id = hosts.first(where: { $0.value == host })?.key,
                let f = owner.rig.lights.first(where: { $0.id == id })
            else { return }
            responses[id] = Date()
            if owner.connected.insert(id).inserted { owner.diagnose() }
            guard Date() > (owner.ignore[id] ?? .distantPast) else { return }
            let value = state.look(previous: owner.applied[id] ?? f.steady)
            owner.powers[id] = state.onOff == 1
            if owner.applied[id] != value {
                owner.applied[id] = value
                if owner.selected.count == 1 && owner.selected.first?.id == id && !owner.adjusting {
                    owner.look = value
                }
            }
        }
    }
    @discardableResult private func send(_ data: Data, to host: String, port: UInt16 = 4003) -> Bool {
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { return false }
        let result = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { destination in
                data.withUnsafeBytes {
                    sendto(
                        fd, $0.baseAddress, $0.count, 0, destination,
                        socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        if result < 0 { owner?.goveeStatus = "Check Wi-Fi and Local Network access, then scan again." }
        return result == data.count
    }
    func scan() {
        guard combined else { return }
        lastScan = Date()
        guard openSocket() else {
            owner?.goveeStatus = "Cannot listen on UDP 4002. Close other LAN controllers and retry."
            return
        }
        if send(GoveeProtocol.scan, to: discoveryHost, port: 4001) {
            owner?.goveeStatus = "Scanning the local network…"
        }
    }
    func query(_ id: String) {
        if let host = hosts[id] { send(GoveeProtocol.status, to: host) }
    }
    func remove(_ id: String) {
        commands.removeValue(forKey: id)?.cancel()
        hosts[id] = nil
        seen[id] = nil
        responses[id] = nil
        owner?.goveeNearby[id] = nil
        owner?.connected.remove(id)
        owner?.powers[id] = nil
    }
    func tick() {
        guard let owner else { return }
        let elapsed = Date().timeIntervalSince(lastScan)
        if elapsed > 5 && owner.goveeStatus == "Scanning the local network…" {
            owner.goveeStatus = "No replies. Check LAN Control and Local Network access."
        }
        for (id, date) in seen where Date().timeIntervalSince(date) > 35 && owner.goveeNearby[id] != nil {
            remove(id)
        }
        let saved = owner.rig.lights.filter(\.isGovee)
        for light in saved {
            let id = light.id
            if Date().timeIntervalSince(responses[id] ?? .distantPast) > 14 {
                if owner.connected.remove(id) != nil {
                    owner.powers[id] = nil
                    owner.diagnose()
                }
            }
            if commands[id] == nil { query(id) }
        }
        if elapsed > 20 && saved.contains(where: { !owner.connected.contains($0.id) }) { scan() }
        if saved.isEmpty && elapsed > 40 && reader != nil {
            reader?.cancel()
            reader = nil
            fd = -1
        }
    }
    func apply(_ command: Command, id: String) -> Bool {
        let packets = GoveeProtocol.packets(command)
        guard let host = hosts[id], let first = packets.first, send(first, to: host) else { return false }
        commands[id]?.cancel()
        owner?.ignore[id] = Date().addingTimeInterval(0.65)
        switch command {
        case .power(let on): owner?.powers[id] = on
        case .light(let value): owner?.applied[id] = value
        }
        commands[id] = Task { [weak self] in
            for packet in packets.dropFirst() {
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
                guard self?.hosts[id] == host else {
                    self?.commands[id] = nil
                    return
                }
                self?.send(packet, to: host)
            }
            do { try await Task.sleep(for: .milliseconds(750)) } catch { return }
            self?.commands[id] = nil
            self?.query(id)
        }
        return true
    }
}
