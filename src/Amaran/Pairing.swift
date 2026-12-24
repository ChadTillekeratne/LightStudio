import CoreBluetooth
import SwiftUI

@MainActor
final class Enrollment: NSObject, @preconcurrency CBPeripheralDelegate {
    weak var owner: Controller?
    var peer: CBPeripheral?
    var writer: CBCharacteristic?
    var pending = [Data]()
    var input = Data()
    var started = Date()
    let service = CBUUID(string: "1827")
    let tx = CBUUID(string: "2ADB"), rx = CBUUID(string: "2ADC")
    func start(_ id: String) {
        guard let owner, let p = owner.candidates[id], owner.newLights[id] != nil, peer == nil else { return }
        owner.setupStatus = "Connecting to new light…"
        owner.joining = true
        peer = p
        p.delegate = self
        started = Date()
        owner.manager.connect(p)
    }
    func finish(_ status: String) {
        guard let owner else { return }
        if let peer {
            self.peer = nil
            owner.manager.cancelPeripheralConnection(peer)
        }
        writer = nil
        pending = []
        input = Data()
        owner.joining = false
        owner.setupStatus = status
        owner.bridge?.pipe(["cancelPair": true])
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === peer, let s = p.services?.first(where: { $0.uuid == service }) else { return }
        p.discoverCharacteristics([tx, rx], for: s)
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard p === peer, let reader = s.characteristics?.first(where: { $0.uuid == rx }) else { return }
        writer = s.characteristics?.first(where: { $0.uuid == tx })
        p.setNotifyValue(true, for: reader)
    }
    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard p === peer, writer != nil, c.isNotifying else { return }
        owner?.setupStatus = "Pairing · Keep light powered on"
        owner?.bridge?.pipe(["beginPair": p.name ?? "amaran " + String(p.identifier.uuidString.suffix(4))])
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard p === peer, let bytes = c.value, let header = bytes.first, header & 63 == 3 else { return }
        let part = header >> 6
        if part < 2 { input = Data() }
        input.append(bytes.dropFirst())
        if input.count > 65 {
            finish("Invalid pairing response")
            return
        }
        if part == 0 || part == 3 {
            owner?.bridge?.pipe(["pairRx": input.base64EncodedString()])
            input = Data()
        }
    }
    func write(_ data: Data) {
        guard let p = peer else { return }
        let limit = p.maximumWriteValueLength(for: .withoutResponse) - 1
        guard limit > 0 else { return }
        var body = data.dropFirst()
        var first = true
        while !body.isEmpty {
            let more = body.count > limit
            let flag: UInt8 = first ? (more ? 64 : 0) : (more ? 128 : 192)
            pending.append(Data([flag | 3]) + body.prefix(limit))
            body = body.dropFirst(limit)
            first = false
        }
        peripheralIsReady(toSendWriteWithoutResponse: p)
    }
    func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) {
        guard p === peer, let writer else { return }
        while !pending.isEmpty && p.canSendWriteWithoutResponse {
            p.writeValue(pending.removeFirst(), for: writer, type: .withoutResponse)
        }
    }
}

struct MeshSetup: View {
    @ObservedObject var light: Controller
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Mesh discovery").font(.caption)
                Spacer()
                Button("Scan") { light.discoverMesh() }.disabled(light.joining)
            }
            Text(light.setupStatus.isEmpty ? light.meshStatus : light.setupStatus).font(.caption)
                .foregroundStyle(.secondary)
            ForEach(light.nearby.keys.sorted().filter { $0.hasPrefix("mesh:") }, id: \.self) { id in
                HStack {
                    Text(light.nearby[id] ?? "amaran")
                    Spacer()
                    Button("Add") { light.add(id) }
                }
            }
            HStack {
                Button("Export Pairing…") { PairingFile.prompt(light, exporting: true) }
                Button("Import Pairing…") { PairingFile.prompt(light, exporting: false) }
            }
            .disabled(light.joining || light.bridge == nil)
            .help("Share amaran pairing with another Mac")
            Text("Pair new light · Experimental").fontWeight(.medium)
            if light.newLights.isEmpty && !light.joining {
                Text("Scanning for unpaired Bluetooth Mesh lights. Put only the new light in pairing mode.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !light.joining {
                ForEach(light.newLights.keys.sorted(), id: \.self) { id in
                    HStack {
                        Text(light.newLights[id] ?? "Mesh light").lineLimit(2)
                        Spacer()
                        Button("Pair…") {
                            let alert = NSAlert()
                            alert.messageText = "Pair " + (light.newLights[id] ?? "this light") + "?"
                            alert.informativeText =
                                "Only continue for your own unpaired amaran light. Bluetooth Mesh setup shares local network keys without a verification code. Other mesh devices can appear here. If setup fails, the new light may require a Bluetooth reset."
                            alert.addButton(withTitle: "Cancel")
                            alert.addButton(withTitle: "Pair light")
                            if alert.runModal() == .alertSecondButtonReturn { light.enrollment.start(id) }
                        }
                    }
                }
            }
        }
    }
}
