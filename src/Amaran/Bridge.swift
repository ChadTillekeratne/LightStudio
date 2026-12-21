import AppKit
import SwiftUI

struct Reading: Codable {
    var id: Int
    var name: String
    var on: Bool
    var brightness: Double
    var temp: Double?
}

@MainActor
final class Light: ObservableObject {
    weak var owner: Controller?
    var connected = false { didSet { if !connected { owner?.lostMesh() } } }
    var status = "Starting Bluetooth" { didSet { owner?.meshStatus = status } }
    private var last = Date.distantPast
    private var process: Process?
    private var input = Pipe()
    private var buffer = Data()

    let radio = Radio()
    init(_ owner: Controller) {
        self.owner = owner
        start()
        radio.begin(self)
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.connected && Date().timeIntervalSince(self.last) > 12 {
                    self.connected = false
                    self.status = "Waiting for light"
                }
                if self.process?.isRunning != true {
                    self.status = "Pairing unavailable"
                    return
                }
                self.radio.tick()
            }
        }
    }

    func start() {
        let p = Process()
        let output = Pipe()
        input = Pipe()
        p.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent(
            "node")
        p.arguments = [
            "--experimental-strip-types",
            Bundle.main.resourceURL!.appendingPathComponent("Mesh/link.mjs").path,
        ]
        p.standardInput = input
        p.standardOutput = output
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            DispatchQueue.main.async { [weak self] in self?.read(chunk) }
        }
        buffer.removeAll()
        do {
            try p.run()
            process = p
        } catch { connected = false }
    }

    func read(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 10) {
            let row = buffer.prefix(upTo: end)
            buffer.removeSubrange(...end)
            if let m = try? JSONSerialization.jsonObject(with: row) as? [String: Any] {
                if let b = m["pairWrite"] as? String, let data = Data(base64Encoded: b) {
                    owner?.enrollment.write(data)
                }
                if m["pairDone"] as? Bool == true {
                    owner?.enrollment.finish("Paired · Finding mesh connection")
                    if !connected { radio.retry() }
                }
                if let error = m["pairError"] as? String { owner?.enrollment.finish(error) }
                if let text = m["setupStatus"] as? String { owner?.setupStatus = text }
                if let devices = m["devices"] as? [[String: Any]] {
                    for device in devices {
                        if let id = device["id"] as? Int, let name = device["name"] as? String {
                            owner?.found(id, name)
                        }
                    }
                }
                if let id = m["match"] as? String { radio.connect(id) }
                if let w = m["write"] as? String, let bytes = Data(base64Encoded: w) { radio.write(bytes) }
                if let t = m["status"] as? String { status = t }
            }
            if let r = try? JSONDecoder().decode(Reading.self, from: row) {
                last = Date()
                radio.verified()
                if !connected { status = "Live Bluetooth reading" }
                connected = true
                owner?.received(r)
            }
        }
    }

    func pipe(_ args: [String: Any]) {
        guard process?.isRunning == true, let bytes = try? JSONSerialization.data(withJSONObject: args) else {
            return
        }

        do { try input.fileHandleForWriting.write(contentsOf: bytes + Data([10])) } catch {
            connected = false
        }
    }

}
