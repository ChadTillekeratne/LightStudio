import CoreBluetooth
import SwiftUI

@MainActor
final class Controller: NSObject, ObservableObject, @preconcurrency CBCentralManagerDelegate,
    @preconcurrency CBPeripheralDelegate
{
    @Published var lanCheck = ""
    private var checkTask: Task<Void, Never>?
    var bluetoothAccess: String {
        switch CBManager.authorization {
        case .allowedAlways: return "Bluetooth · Allowed"
        case .denied: return "Bluetooth · Denied"
        case .restricted: return "Bluetooth · Restricted"
        default: return "Bluetooth · Not yet determined"
        }
    }
    func checkAccess() {
        checkTask?.cancel()
        lanCheck = "Checking local discovery…"
        leaf.scan()
        govee.scan()
        checkTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(7)) } catch { return }
            guard let self, lanCheck == "Checking local discovery…" else { return }
            lanCheck = "Local Network · No replies. Check Wi-Fi and Privacy & Security."
        }
    }
    @Published var showingLeafScenes = false
    @Published var leafPalettes = [String: [String: [UInt32]]]()
    @Published var leafScenes = [String: [String]]()
    @Published var leafPlaying = [String: String]()
    @Published var leafSceneErrors = [String: String]()
    @Published var leafLoading = Set<String>()
    var singleLeaf: String? { selected.count == 1 && includesLeaf ? selected.first?.id : nil }
    lazy var leaf = Nanoleaf(self)
    @Published var leafNearby = [String: String]() { didSet { diagnose() } }
    @Published var leafInfo = [String: LeafAPI.Info]()
    @Published var leafPairing: String?
    @Published var leafStatus = "Scan for Nanoleaf lights on this network."
    lazy var govee = GoveeLAN(self)
    @Published var goveeNearby = [String: String]()
    @Published var goveeStatus = "Enable LAN Control in Govee Home, then scan." {
        didSet { diagnose() }
    }
    var bridge: Light?
    let enrollment = Enrollment()
    @Published var meshStatus = "Starting Bluetooth"
    @Published var setupStatus = ""
    @Published var joining = false
    @Published var newLights = [String: String]()
    var lastMesh = [String: Date]()
    var ignore = [String: Date]()
    var adjusting = false
    let defaults: UserDefaults
    @Published var rig = Rig() {
        didSet { defaults.set(try? JSONEncoder().encode(rig), forKey: "rig.v1") }
    }
    @Published var look = Look()
    @Published var presets = Library(items: [])
    @Published var dropTarget: UUID?
    @Published var naming = false
    @Published var renameID: UUID?
    @Published var sectionName = ""
    @Published var editing = false {
        didSet { if !editing { naming = false } }
    }
    @Published var managing = false { didSet { refreshScan() } }
    @Published var nearby = [String: String]()
    @Published var message = ""
    @Published var connected = Set<String>()
    @Published var addresses = [String: [UInt8]]()
    @Published var powers = [String: Bool]()
    @Published var applied = [String: Look]()
    @Published var radioStatus = "Starting Bluetooth"
    var draft = Scene()
    var manager: CBCentralManager!
    var peers = [String: CBPeripheral]()
    var candidates = [String: CBPeripheral]()
    var controls = [String: CBCharacteristic]()
    var pending = [String: Date]()
    var lastSeen = [String: Date]()
    let service = CBUUID(string: "69400001-B5A3-F393-E0A9-E50E24DCCA99")
    let writeID = CBUUID(string: "69400002-B5A3-F393-E0A9-E50E24DCCA99")
    var selected: [Fixture] { rig.selected }
    var targets: [Fixture] { rig.targets(connected: connected) }
    var ready: Bool { !targets.isEmpty }
    var primary: Fixture? { targets.first ?? selected.first }
    var title: String { selected.first?.name ?? "Add a light" }
    var status: String {
        if selected.isEmpty { return "Open Manage Lights to add a light" }
        if selected.count == 1 && includesLeaf { return ready ? "Connected · Nanoleaf" : leafStatus }
        if selected.count == 1 && includesGovee { return ready ? "Connected · Govee LAN" : goveeStatus }
        if !radioStatus.isEmpty && includesTube { return radioStatus }
        if whiteOnly && !ready { return meshStatus }
        if !message.isEmpty { return message }
        if selected.count == 1 {
            return ready ? (canPlay ? "Connected · Infinity" : "Connected · Standard") : "Reconnecting…"
        }
        return "\(targets.count) available · \(selected.count-targets.count) offline"
    }
    var on: Bool? {
        guard let first = targets.first, let value = powers[first.id],
            targets.allSatisfy({ powers[$0.id] == value })
        else { return nil }
        return value
    }
    func infinity(_ f: Fixture) -> Bool { !f.legacy && addresses[f.id]?.count == 6 }
    var legacy: Bool { targets.contains { $0.legacy } }
    var canPlay: Bool { !colorTargets.isEmpty && colorTargets.allSatisfy(infinity) }
    var activeScene: String? { colorTargets.first.flatMap { applied[$0.id]?.scene?.name } }
    var steady: Look { primary?.steady ?? Look() }
    func sync() {
        showingLeafScenes = false
        if defaults.data(forKey: "devicePresets.v2") == nil { loadDevicePresets() }
        presets.selected = nil
        dropTarget = nil
        renameID = nil
        sectionName = ""
        message = ""
        editing = false
        look = primary.flatMap { applied[$0.id] ?? $0.steady } ?? Look()
        if whiteOnly { look = Studio.white(look) }
        if !includesTube { look.scene = nil }
    }
    func choose(_ id: String) {
        guard rig.lights.contains(where: { $0.id == id }) else { return }
        rig.all = false
        rig.selection = [id]
        sync()
    }

    func focusParticipant(_ members: [Fixture]) {
        guard let first = members.first else { return }
        let current = members.first { rig.selection.contains($0.id) }
        choose((current ?? members.first { connected.contains($0.id) } ?? first).id)
    }

    func selectMode(_ mode: Int) {
        showingLeafScenes = mode == 3 && singleLeaf != nil
        if showingLeafScenes, let id = singleLeaf {
            leaf.loadScenes(id)
            return
        }
        if let scene = look.scene { draft = scene }
        if mode == 2 {
            look.scene = draft
        } else {
            if look.scene != nil { look = steady }
            look.scene = nil
            look.rgb = mode == 1
        }
    }
    #if LAN_TEST
        init(testDefaults: UserDefaults) {
            defaults = testDefaults
            super.init()
        }
    #endif
    override init() {
        defaults = .standard
        super.init()
        if let data = defaults.data(forKey: "rig.v1"),
            let state = try? JSONDecoder().decode(Rig.self, from: data)
        {
            rig = state
        } else if let id = defaults.string(forKey: "peripheral") {
            let old =
                defaults.data(forKey: "look").flatMap { try? JSONDecoder().decode(Look.self, from: $0) }
                ?? Look()
            rig = Rig(
                lights: [
                    Fixture(id: id, name: "TL60 RGB", legacy: defaults.bool(forKey: "legacy"), steady: old)
                ], selection: [id])
        }
        if let data = defaults.data(forKey: "saved"),
            let list = try? JSONDecoder().decode([Look].self, from: data)
        {
            presets = Library(items: list)
        } else {
            presets = Library(items: [
                Look(brightness: 20, temp: 3000), Look(brightness: 40, temp: 5600),
                Look(rgb: true, brightness: 35, hue: 275),
            ])
        }
        migrate()
        rig.normalizeSelection()
        if let data = defaults.data(forKey: "presetLibrary.v1"),
            let library = try? JSONDecoder().decode(Library.self, from: data), !library.shelves.isEmpty
        {
            presets = library
        } else {
            saveLegacyLibrary()
        }
        loadDevicePresets()
        sync()
        enrollment.owner = self
        bridge = Light(self)
        if combined
            && (rig.lights.contains(where: \.isLeaf) || CommandLine.arguments.contains("--scan-nanoleaf"))
        {
            leaf.scan()
        }
        if combined
            && (rig.lights.contains(where: \.isGovee) || CommandLine.arguments.contains("--scan-govee"))
        {
            govee.scan()
        }
        manager = CBCentralManager(delegate: self, queue: .main)
        if combined && CommandLine.arguments.contains("--check-access") { checkAccess() }
        Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }
    func clear(_ id: String) {
        peers[id] = nil
        controls[id] = nil
        pending[id] = nil
        connected.remove(id)
        powers[id] = nil
        message = ""
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            radioStatus = ""
            retryMissing()
        } else {
            for id in Array(peers.keys) { clear(id) }
            candidates.removeAll()
            nearby.removeAll()
            lastSeen.removeAll()
            radioStatus =
                central.state == .unauthorized
                ? "Allow Bluetooth in System Settings" : "Bluetooth unavailable"
        }
    }
    func tick() {
        if combined {
            govee.tick()
            leaf.tick()
        }
        guard manager.state == .poweredOn else { return }
        if joining && Date().timeIntervalSince(enrollment.started) > 50 {
            enrollment.finish("Pairing timed out")
        }
        for (id, date) in lastMesh where Date().timeIntervalSince(date) > max(12, Double(meshIDs.count)) {
            if connected.remove(id) != nil {
                message = ""
                diagnose()
            }
        }
        for (id, date) in pending where Date().timeIntervalSince(date) > 14 {
            if let p = peers[id] { manager.cancelPeripheralConnection(p) }
            clear(id)
        }
        for (id, date) in lastSeen where Date().timeIntervalSince(date) > 20 {
            newLights[id] = nil
            nearby[id] = nil
            candidates[id] = nil
            lastSeen[id] = nil
        }
        retryMissing()
    }
    func retry() {
        if combined && (includesLeaf || managing) { leaf.scan() }
        if combined && (includesGovee || managing) { govee.scan() }
        guard manager.state == .poweredOn else { return }
        if includesMesh || meshIDs.isEmpty { bridge?.radio.retry() }
        for f in selected where f.isTube {
            if let p = peers[f.id] { manager.cancelPeripheralConnection(p) }
            clear(f.id)
        }
        manager.stopScan()
        retryMissing()
    }
    func retryMissing() {
        let ids = rig.lights.filter { peers[$0.id] == nil }.compactMap { UUID(uuidString: $0.id) }
        if !ids.isEmpty {
            for p in manager.retrievePeripherals(withIdentifiers: ids) where p.state != .disconnecting {
                connect(p)
            }
        }
        refreshScan()
    }
    func refreshScan() {
        guard manager?.state == .poweredOn else { return }
        if managing || rig.lights.isEmpty
            || rig.lights.contains(where: { $0.isTube && !connected.contains($0.id) })
        {
            if !manager.isScanning {
                manager.scanForPeripherals(
                    withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
                for p in manager.retrieveConnectedPeripherals(withServices: [service]) {
                    discover(p, p.name ?? "")
                }
            }
        } else if manager.isScanning {
            manager.stopScan()
        }
    }
    func centralManager(
        _ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData info: [String: Any],
        rssi: NSNumber
    ) {
        if managing || rig.lights.isEmpty,
            let data = (info[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data])?[enrollment.service],
            data.count >= 18
        {
            let id = p.identifier.uuidString
            let title =
                (info[CBAdvertisementDataLocalNameKey] as? String ?? p.name ?? "Mesh device") + " · "
                + String(id.suffix(4))
            candidates[id] = p
            lastSeen[id] = Date()
            if newLights[id] != title { newLights[id] = title }
            return
        }
        discover(p, (info[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? "")
    }
    func discover(_ p: CBPeripheral, _ name: String) {
        guard combined else { return }
        let id = p.identifier.uuidString
        if rig.lights.contains(where: { $0.id == id }) {
            connect(p)
            return
        }
        let n = (name + " " + (p.name ?? "")).uppercased().replacingOccurrences(of: " ", with: "")
        guard n.contains("TL60") || n.contains("20210036") || n.contains("20230064") else { return }
        lastSeen[id] = Date()
        candidates[id] = p
        if nearby[id] != name { nearby[id] = name }
    }
    func add(_ id: String) {
        if let name = goveeNearby.removeValue(forKey: id) {
            rig.lights.append(Fixture(id: id, name: name))
            choose(id)
            govee.query(id)
            return
        }
        if id.hasPrefix("mesh:"), let name = nearby.removeValue(forKey: id) {
            rig.lights.append(Fixture(id: id, name: name))
            choose(id)
            discoverMesh()
            return
        }
        guard let p = candidates[id], !rig.lights.contains(where: { $0.id == id }) else { return }
        rig.lights.append(Fixture(id: id, name: "TL60 · " + String(id.suffix(4))))
        newLights[id] = nil
        nearby[id] = nil
        candidates[id] = nil
        lastSeen[id] = nil
        choose(id)
        connect(p)
    }
    func forget(_ id: String) {
        if id.hasPrefix("leaf:") { leaf.forget(id) }
        if id.hasPrefix("govee:") { govee.remove(id) }
        rig.remove(id)
        guard !rig.lights.contains(where: { $0.id == id }) else { return }
        if let p = peers[id] { manager.cancelPeripheralConnection(p) }
        clear(id)
        applied[id] = nil
        sync()
        refreshScan()
    }
    func connect(_ p: CBPeripheral) {
        let id = p.identifier.uuidString
        guard peers[id] == nil else { return }
        peers[id] = p
        p.delegate = self
        pending[id] = Date()
        manager.connect(p)
    }
    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        if enrollment.peer === p {
            p.discoverServices([enrollment.service])
            return
        }
        guard peers[p.identifier.uuidString] === p else { return }
        p.discoverServices([service])
    }
    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        let id = p.identifier.uuidString
        if peers[id] === p && p.state == .disconnected {
            clear(id)
            refreshScan()
        }
    }
    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        if enrollment.peer === p {
            enrollment.finish("Could not connect")
            return
        }
        if peers[p.identifier.uuidString] === p { clear(p.identifier.uuidString) }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard peers[p.identifier.uuidString] === p else { return }
        if let s = p.services?.first(where: { $0.uuid == service }) {
            p.discoverCharacteristics([writeID], for: s)
        }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        let id = p.identifier.uuidString
        guard peers[id] === p,
            let ch = s.characteristics?.first(where: {
                $0.uuid == writeID && !$0.properties.intersection([.write, .writeWithoutResponse]).isEmpty
            })
        else { return }
        controls[id] = ch
        pending[id] = nil
        connected.insert(id)
        addresses[id] = Array(defaults.data(forKey: id) ?? Data())
        message = ""
        refreshScan()
        diagnose()
        guard let name = p.name, !name.isEmpty else { return }
        Task {
            let bytes = await Task.detached { Self.lookup(name) }.value
            guard self.peers[id] === p, bytes.count == 6 else { return }
            self.addresses[id] = bytes
            self.defaults.set(Data(bytes), forKey: id)
            self.diagnose()
        }
    }
    func diagnose() {
        guard defaults === UserDefaults.standard else { return }
        let tubes = rig.lights.filter { $0.isTube && connected.contains($0.id) }.count
        let lan = connected.filter { $0.hasPrefix("govee:") }.count
        let summary =
            "amaran \(connected.intersection(meshIDs).count) · NEEWER \(tubes) · Govee \(lan) · nearby \(goveeNearby.count) · Nanoleaf \(connected.filter { $0.hasPrefix("leaf:") }.count) · scenes \(leafScenes.values.reduce(0) { $0 + $1.count }) · palettes \(leafPalettes.values.reduce(0) { $0 + $1.count }) · available \(leafNearby.count) · \(bluetoothAccess) · \(lanCheck)"
        try? summary.write(
            to: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
                "Library/Caches/" + (combined ? "LightStudio" : "AmaranMini") + ".status"), atomically: true,
            encoding: .utf8)
    }
    private var pendingPresets = [String: Task<Void, Never>]()
    func cancelPendingPreset(_ id: String) {
        pendingPresets.removeValue(forKey: id)?.cancel()
    }
    func applyPreset(_ value: Look, to devices: [Fixture]) {
        let plan = devices.filter { connected.contains($0.id) }.map {
            ($0, Studio.presetAction(value, for: $0, power: powers[$0.id], infinity: infinity($0)))
        }
        var sent = 0
        for (fixture, action) in plan {
            let id = fixture.id
            switch action {
            case .skip: continue
            case .apply:
                sent += dispatch(for: fixture) { _ in .light(value) }
            case .wakeThenApply:
                guard dispatch(for: fixture, { _ in .power(true) }) == 1 else { continue }
                sent += 1
                pendingPresets[id] = Task { @MainActor [weak self] in
                    do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                    guard let self, !Task.isCancelled else { return }
                    self.pendingPresets[id] = nil
                    guard self.connected.contains(id), self.powers[id] == true else { return }
                    self.dispatch(for: fixture) { _ in .light(value) }
                }
            }
        }
        message = sent == 0 ? "No matching lights available" : "Sent to \(sent) of \(devices.count) assigned lights"
    }
    func send(_ cmd: Command) { dispatch { _ in cmd } }
    func stopScene() {
        guard ready else { return }
        presets.selected = nil
        look = steady
        dispatch { $0.isTube ? .light($0.steady) : nil }
    }
    func saveScene(_ scene: Snapshot) {
        if let i = rig.snapshots.firstIndex(where: { $0.id == scene.id }) {
            rig.snapshots[i] = scene
        } else {
            rig.snapshots.insert(scene, at: 0)
        }
    }

    func recall(_ snapshot: Snapshot) {
        let members = snapshot.participants(in: rig)
        guard !members.isEmpty else { return }
        focusParticipant(members)
        var sent = 0
        for f in members where connected.contains(f.id) {
            let id = f.id
            guard let value = snapshot.looks[id] else { continue }
            pendingPresets.removeValue(forKey: id)?.cancel()
            let power = snapshot.power?[id]
            if power == false {
                sent += dispatch(for: f) { _ in .power(false) }
                continue
            }
            if let name = snapshot.nanoleaf?[id] {
                guard f.isLeaf, leafScenes[id]?.contains(name) == true else { continue }
                if leaf.effect(name, id: id, brightness: value.brightness, wake: power == true) { sent += 1 }
                continue
            }
            guard f.acceptsPreset(value), value.scene == nil || infinity(f) else { continue }
            if power == true && (f.isTube || powers[id] != true) {
                guard dispatch(for: f, { _ in .power(true) }) == 1 else { continue }
                pendingPresets[id] = Task { @MainActor [weak self] in
                    do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                    guard let self, !Task.isCancelled, self.connected.contains(id),
                        self.rig.lights.contains(where: { $0.id == id }), self.powers[id] == true
                    else { return }
                    self.pendingPresets[id] = nil
                    self.dispatch(for: f) { _ in .light(value) }
                }
                sent += 1
            } else {
                sent += dispatch(for: f) { _ in .light(value) }
            }
        }
        if let f = targets.first(where: { snapshot.power?[$0.id] != false }), let value = snapshot.looks[f.id]
        {
            look = value
        }
        message = "Scene sent to \(sent) of \(snapshot.looks.count) lights"
    }
    @discardableResult
    private func dispatch(for fixed: Fixture? = nil, _ command: (Fixture) -> Command?) -> Int {
        var sent = 0
        let recipients = fixed.map { [$0] } ?? targets
        for f in recipients {
            guard let cmd = command(f) else { continue }
            pendingPresets.removeValue(forKey: f.id)?.cancel()
            let id = f.id
            if f.isLeaf {
                if leaf.apply(cmd, id: id) { sent += 1 }
                continue
            }
            if f.isGovee {
                if govee.apply(cmd, id: id) { sent += 1 }
                continue
            }
            if let node = f.node {
                if emitMesh(cmd, id: id, node: node) { sent += 1 }
                continue
            }
            guard let p = peers[id], p.state == .connected, let ch = controls[id] else { continue }
            let bytes = cmd.packet(address: infinity(f) ? addresses[id]! : [])
            guard !bytes.isEmpty else { continue }
            let type: CBCharacteristicWriteType =
                ch.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
            p.writeValue(bytes, for: ch, type: type)
            sent += 1
            switch cmd {
            case .power(let value): powers[id] = value
            case .light(let value):
                applied[id] = value
                if value.scene == nil, let i = rig.lights.firstIndex(where: { $0.id == id }) {
                    rig.lights[i].steady = value
                }
            }
        }
        if fixed == nil {
            message =
                sent == 0 ? "No matching lights available" : "Sent to \(sent) of \(selected.count) selected"
        }
        return sent
    }
    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        if error != nil { message = "Write failed · Reconnect" }
    }
    func store() {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        defaults.set(data, forKey: "devicePresets.v2")
    }

    func saveLegacyLibrary() {
        defaults.set(try? JSONEncoder().encode(presets), forKey: "presetLibrary.v1")
        defaults.set(try? JSONEncoder().encode(presets.items), forKey: "saved")
    }
}
