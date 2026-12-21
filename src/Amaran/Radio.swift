import CoreBluetooth
import Foundation

@MainActor
final class Radio: NSObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    weak var light: Light?
    var manager: CBCentralManager!
    let service = CBUUID(string: "1828"), tx = CBUUID(string: "2ADD"), rx = CBUUID(string: "2ADE")
    var candidates = [String: CBPeripheral]()
    var peer: CBPeripheral?
    var writer: CBCharacteristic?
    var part = Data()
    var since = Date()
    var attempts = 0
    let savedID = "verifiedProxy"
    func verified() {
        guard let peer else { return }
        since = Date()
        attempts = 0
        let id = peer.identifier.uuidString
        if UserDefaults.standard.string(forKey: savedID) != id {
            UserDefaults.standard.set(id, forKey: savedID)
        }
    }
    func retry() {
        attempts = 0
        if let peer {
            manager.cancelPeripheralConnection(peer)
        } else if manager.state == .poweredOn {
            scan()
        }
    }
    var pending = [Data]()
    func begin(_ owner: Light) {
        light = owner
        manager = CBCentralManager(delegate: self, queue: .main)
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            scan()
        } else {
            clear()
            light?.status =
                central.state == .unauthorized
                ? "Allow Bluetooth in System Settings" : "Bluetooth unavailable"
        }
    }
    func clear() {
        light?.connected = false
        writer = nil
        peer = nil
        pending = []
        part = Data()
        candidates = [:]
        light?.pipe(["reset": true])
    }
    func scan() {
        clear()
        guard manager.state == .poweredOn else { return }
        manager.stopScan()
        since = Date()
        attempts += 1
        let known = UserDefaults.standard.string(forKey: savedID).flatMap(UUID.init(uuidString:))
        let active = manager.retrieveConnectedPeripherals(withServices: [service])
        if attempts % 2 == 1 {
            let existing = active.first { $0.identifier == known }
            let cached = known.flatMap { manager.retrievePeripherals(withIdentifiers: [$0]).first }
            if let p = existing ?? cached {
                candidates[p.identifier.uuidString] = p
                connect(p.identifier.uuidString)
                return
            }
        }
        light?.status = attempts == 1 ? "Looking for amaran lights" : "No signal · Retrying (\(attempts))"
        manager.scanForPeripherals(
            withServices: attempts % 2 == 0 ? nil : [service],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }
    func centralManager(
        _ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData info: [String: Any],
        rssi: NSNumber
    ) {
        guard peer == nil else { return }
        if p.identifier.uuidString == UserDefaults.standard.string(forKey: savedID) {
            candidates[p.identifier.uuidString] = p
            connect(p.identifier.uuidString)
            return
        }
        guard let data = (info[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data])?[service] else {
            return
        }
        let id = p.identifier.uuidString
        candidates[id] = p
        light?.pipe(["ad": data.base64EncodedString(), "id": id])
    }
    func connect(_ id: String) {
        guard peer == nil, let p = candidates[id] else { return }
        manager.stopScan()
        peer = p
        since = Date()
        p.delegate = self
        light?.status = "Connecting"
        manager.connect(p)
    }
    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        guard peer === p else { return }
        since = Date()
        p.discoverServices([service])
    }
    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        if peer === p { scan() }
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        if peer === p { scan() }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard peer === p else { return }
        if let s = p.services?.first(where: { $0.uuid == service }) {
            p.discoverCharacteristics([rx, tx], for: s)
        }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard peer === p else { return }
        writer = s.characteristics?.first(where: { $0.uuid == tx })
        if let reader = s.characteristics?.first(where: { $0.uuid == rx }) {
            light?.status = "Waiting for mesh beacon"
            p.setNotifyValue(true, for: reader)
        }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard peer === p, let bytes = c.value, let h = bytes.first else { return }
        let flag = h >> 6
        if flag < 2 { part = Data([h & 63]) }
        part.append(bytes.dropFirst())
        if flag == 0 || flag == 3 {
            light?.pipe(["rx": part.base64EncodedString()])
            part = Data()
        }
    }
    func write(_ bytes: Data) {
        guard let p = peer, let kind = bytes.first else { return }
        let limit = p.maximumWriteValueLength(for: .withoutResponse) - 1
        guard limit > 0 else { return }
        var body = bytes.dropFirst()
        var first = true
        while !body.isEmpty {
            let more = body.count > limit
            let sar: UInt8 = first ? (more ? 64 : 0) : (more ? 128 : 192)
            pending.append(Data([kind | sar]) + body.prefix(limit))
            body = body.dropFirst(limit)
            first = false
        }
        drain()
    }
    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) { drain() }
    func drain() {
        guard let p = peer, let c = writer else { return }
        while !pending.isEmpty && p.canSendWriteWithoutResponse {
            p.writeValue(pending.removeFirst(), for: c, type: .withoutResponse)
        }
    }
    func tick() {
        guard manager.state == .poweredOn else { return }
        let elapsed = Date().timeIntervalSince(since)
        if peer == nil {
            if elapsed > 10 || !manager.isScanning { scan() }
            return
        }
        if let p = peer, elapsed > (writer == nil ? 8 : 15) {
            light?.status = "Reconnecting"
            manager.cancelPeripheralConnection(p)
        } else if writer != nil {
            light?.pipe(["poll": true])
        }
    }
}
