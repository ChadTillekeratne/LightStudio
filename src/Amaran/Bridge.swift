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
    private var transferID: String?
    private var destination: URL?

    func transfer(password: String, url: URL, exporting: Bool) {
        guard transferID == nil, process?.isRunning == true else {
            PairingFile.notice("Pairing helper is busy or unavailable.")
            return
        }
        let id = UUID().uuidString
        var request: [String: Any] = [
            "transferID": id, "transfer": exporting ? "export" : "import", "password": password
        ]
        if !exporting {
            guard let file = try? FileHandle(forReadingFrom: url) else {
                PairingFile.notice("Cannot open this file.")
                return
            }
            defer { try? file.close() }
            guard let bytes = try? file.read(upToCount: 1048577), bytes.count <= 1048576 else {
                PairingFile.notice("Invalid pairing file.")
                return
            }
            request["archive"] = bytes.base64EncodedString()
        }
        transferID = id
        destination = exporting ? url : nil
        pipe(request)
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, self.transferID == id else { return }
            self.transferID = nil
            self.destination = nil
            PairingFile.notice("No response. Reopen LightStudio and check Manage Lights.")
        }
    }

    private func finishTransfer(_ response: [String: Any]) {
        guard let id = response["transferID"] as? String, id == transferID else { return }
        let url = destination
        transferID = nil
        destination = nil
        if let error = response["failure"] as? String { PairingFile.notice(error); return }
        if let url, let value = response["archive"] as? String, let data = Data(base64Encoded: value) {
            do {
                try data.write(to: url, options: .atomic)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch { PairingFile.notice("Could not save the encrypted file.") }
        } else if response["imported"] as? Bool == true {
            UserDefaults.standard.removeObject(forKey: radio.savedID)
            radio.retry()
            PairingFile.notice("Pairing imported. Quit the other Mac’s controller if the light stays offline.")
        }
    }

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
                if m["transferID"] != nil { finishTransfer(m); continue }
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
