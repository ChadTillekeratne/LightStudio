import Foundation

@MainActor
final class Nanoleaf: NSObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate
{
    weak var owner: Controller?
    private var browser: NetServiceBrowser?
    private var services = [String: NetService]()
    private var serviceIDs = [String: String]()
    private var endpoints = [String: URL]()
    private var tokens = [String: String]()
    private var tasks = [String: Task<Void, Never>]()
    private var catalogTasks = [String: Task<Void, Never>]()
    private var loadingKeys = Set<String>()
    private var denied = Set<String>()
    private var lastScan = Date.distantPast
    init(_ owner: Controller) { self.owner = owner }

    func scan() {
        guard combined else { return }
        lastScan = Date()
        browser?.stop()
        services.values.forEach { $0.stop() }
        services.removeAll()
        serviceIDs.removeAll()
        owner?.leafNearby.removeAll()
        owner?.leafStatus = "Looking for Nanoleaf lights…"
        let next = NetServiceBrowser()
        browser = next
        next.delegate = self
        next.searchForServices(ofType: "_nanoleafapi._tcp.", inDomain: "local.")
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        owner?.leafStatus = "Check Local Network access and scan again."
        owner?.lanCheck = "Discovery failed. Check Local Network in Privacy & Security."
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        guard browser === self.browser else { return }
        services[service.name] = service
        service.delegate = self
        service.resolve(withTimeout: 5)
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        guard browser === self.browser, let old = services.removeValue(forKey: service.name) else { return }
        if let id = serviceIDs.removeValue(forKey: service.name), !serviceIDs.values.contains(id) {
            owner?.leafNearby[id] = nil
        }
        old.stop()
    }
    func netServiceDidResolveAddress(_ sender: NetService) {
        guard services[sender.name] === sender, let owner, let host = sender.hostName?.lowercased(),
            host.hasSuffix(".local."), sender.port == 16021
        else { return }
        let txt = sender.txtRecordData().map(NetService.dictionary(fromTXTRecord:)) ?? [:]
        let hardware = txt["eui64"].flatMap { String(data: $0, encoding: .utf8) }
        let id = LeafAPI.identifier(host: host, hardware: hardware)
        // Some firmware advertises a Bonjour label containing spaces, unusable as an HTTP host.
        let addresses = (sender.addresses ?? []).compactMap { data -> String? in
            guard data.count >= MemoryLayout<sockaddr_in>.size else { return nil }
            let addr = data.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
            guard addr.sin_family == AF_INET else { return nil }
            let ip = UInt32(bigEndian: addr.sin_addr.s_addr)
            guard ip >> 24 == 10 || ip >> 20 == 0xac1 || ip >> 16 == 0xc0a8 || ip >> 16 == 0xa9fe else {
                return nil
            }
            return String(cString: inet_ntoa(addr.sin_addr))
        }
        let safe = host.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46
        }
        guard let target = addresses.first ?? (safe ? String(host.dropLast()) : nil),
            let url = URL(string: "http://\(target):16021/api/v1")
        else {
            owner.leafStatus = "Nanoleaf found, but no usable local address."
            return
        }
        serviceIDs[sender.name] = id
        owner.lanCheck = "Local Network · Nanoleaf discovery verified"
        endpoints[id] = url
        if owner.rig.lights.contains(where: { $0.id == id }) {
            if !denied.contains(id) {
                if tokens[id] == nil {
                    guard loadingKeys.insert(id).inserted else { return }
                    let name = sender.name
                    owner.leafStatus = "Waiting for Keychain access…"
                    Task { [weak self] in
                        let token = await Task.detached { LeafKeychain.load(id) }.value
                        guard let self else { return }
                        loadingKeys.remove(id)
                        guard owner.rig.lights.contains(where: { $0.id == id }), tokens[id] == nil else { return }
                        if let token {
                            tokens[id] = token
                            poll(id)
                        } else {
                            denied.insert(id)
                            owner.leafNearby[id] = name
                            owner.leafStatus = "Check Keychain access or pair this light again."
                        }
                    }
                    return
                }
                poll(id)
            }
        }
        if tokens[id] == nil || denied.contains(id) {
            owner.leafNearby[id] = sender.name
            owner.leafStatus =
                "In the Nanoleaf app, open Device Settings → Connect to API. Click Pair here within 30 seconds."
        } else if owner.leafNearby.isEmpty {
            owner.leafStatus = "Nanoleaf discovered."
        }
    }
    func tick() {
        guard let owner else { return }
        let saved = owner.rig.lights.filter(\.isLeaf)
        for f in saved { poll(f.id) }
        let age = Date().timeIntervalSince(lastScan)
        if age > 6 && owner.leafStatus == "Looking for Nanoleaf lights…" {
            owner.leafStatus = "No devices found. Check Wi-Fi and Local Network access."
        }
        if age > 30 && saved.contains(where: { !owner.connected.contains($0.id) && !denied.contains($0.id) })
        {
            scan()
        }
    }
    func pair(_ id: String) {
        guard let owner, let base = endpoints[id], let name = owner.leafNearby[id], owner.leafPairing == nil
        else { return }
        owner.leafPairing = id
        owner.leafStatus = "Requesting access…"
        tasks[id]?.cancel()
        tasks[id] = Task { [weak self] in
            guard let self else { return }
            defer {
                owner.leafPairing = nil
                tasks[id] = nil
            }
            do {
                let data = try await LeafAPI.request(base)
                try Task.checkCancellation()
                let token = try JSONDecoder().decode(LeafAPI.Pair.self, from: data).auth_token
                guard LeafAPI.validToken(token) else { throw LeafAPI.Failure.invalidToken }
                try LeafKeychain.save(token, id: id)
                tokens[id] = token
                denied.remove(id)
                if !owner.rig.lights.contains(where: { $0.id == id }) {
                    owner.rig.lights.append(Fixture(id: id, name: name))
                }
                owner.leafNearby[id] = nil
                owner.choose(id)
                owner.leafStatus = "Paired. Reading light…"
                try await read(id, base, token)
            } catch LeafAPI.Failure.keychain {
                owner.leafStatus = "Unable to save access in Keychain."
            } catch LeafAPI.Failure.pairingDenied(let status) {
                owner.leafStatus =
                    "Pairing refused (HTTP \(status)). Tap Connect to API in Nanoleaf device settings, then Pair here within 30 seconds."
            } catch LeafAPI.Failure.invalidToken {
                owner.leafStatus = "Unexpected authorization format. No credential saved."
            } catch LeafAPI.Failure.denied {
                denied.insert(id)
                owner.leafNearby[id] = name
                owner.leafStatus = "Nanoleaf issued a token but refused the status request. Pair again."
            } catch {
                owner.leafStatus = "Could not read Nanoleaf. Check its local API and Wi-Fi."
            }
        }
    }
    private func read(_ id: String, _ base: URL, _ token: String) async throws {
        let data = try await LeafAPI.request(base, token: token)
        try Task.checkCancellation()
        let info = try JSONDecoder().decode(LeafAPI.Info.self, from: data)
        guard let owner, let light = owner.rig.lights.first(where: { $0.id == id }) else { return }
        owner.leafInfo[id] = info
        owner.powers[id] = info.state.on.value
        if owner.connected.insert(id).inserted {
            if owner.leafNearby.isEmpty { owner.leafStatus = "Connected via local network." }
            owner.diagnose()
            loadScenes(id)
        }
        if info.state.colorMode == "effect" {
            let active: String?
            if let name = info.effects?.select {
                active = name
            } else {
                active = try? await LeafAPI.selectedScene(base, token: token)
            }
            try Task.checkCancellation()
            if let active { owner.leafPlaying[id] = active }
        } else {
            owner.leafPlaying[id] = nil
        }
        let look = info.look(owner.applied[id] ?? light.steady)
        if owner.applied[id] != look {
            owner.applied[id] = look
            if owner.selected.count == 1 && owner.selected.first?.id == id && !owner.adjusting {
                owner.look = look
            }
        }
    }
    private func poll(_ id: String) {
        if tasks[id] == nil { _ = schedule(id, path: "", body: nil) }
    }
    private func schedule(
        _ id: String, path: String, body: Data?, brightness: Double? = nil, wake: Bool = true
    ) -> Bool {
        guard let base = endpoints[id], let token = tokens[id], !denied.contains(id) else { return false }
        tasks[id]?.cancel()
        tasks[id] = Task { [weak self] in
            guard let self, let owner else { return }
            defer { if !Task.isCancelled { tasks[id] = nil } }
            do {
                if let body {
                    if path == "effects" && wake && owner.powers[id] != true {
                        let on = try JSONSerialization.data(withJSONObject: ["on": ["value": true]])
                        _ = try await LeafAPI.request(base, token: token, path: "state", body: on)
                        try await Task.sleep(for: .milliseconds(250))
                    }
                    _ = try await LeafAPI.request(base, token: token, path: path, body: body)
                    if path == "effects" {
                        owner.leafSceneErrors[id] = nil
                        if let brightness {
                            try await Task.sleep(for: .milliseconds(200))
                            let level = try JSONSerialization.data(withJSONObject: [
                                "brightness": ["value": Int(brightness.rounded())]
                            ])
                            _ = try await LeafAPI.request(base, token: token, path: "state", body: level)
                        }
                    }
                    try await Task.sleep(for: .milliseconds(500))
                }
                try await read(id, base, token)
            } catch {
                guard !Task.isCancelled else { return }
                if path == "effects", body != nil, case LeafAPI.Failure.unavailable = error {
                    owner.leafSceneErrors[id] = "Could not start scene. Refresh and try again."
                    return
                }
                if case LeafAPI.Failure.denied = error {
                    denied.insert(id)
                    owner.leafNearby[id] = owner.rig.lights.first(where: { $0.id == id })?.name
                    owner.leafStatus = "Authorization expired. Enable API pairing and pair again."
                } else {
                    owner.leafStatus = "Nanoleaf did not respond. Check Wi-Fi or scan again."
                }
                owner.connected.remove(id)
                owner.powers[id] = nil
                owner.diagnose()
            }
        }
        return true
    }
    func apply(_ command: Command, id: String) -> Bool {
        guard let payload = LeafAPI.payload(command, info: owner?.leafInfo[id]),
            let body = try? JSONSerialization.data(withJSONObject: payload),
            schedule(id, path: "state", body: body)
        else { return false }
        switch command {
        case .power(let on): owner?.powers[id] = on
        case .light(let look): owner?.applied[id] = look
        }
        return true
    }
    func loadScenes(_ id: String) {
        guard let owner, let base = endpoints[id], let token = tokens[id], owner.connected.contains(id),
            catalogTasks[id] == nil
        else { return }
        owner.leafLoading.insert(id)
        owner.leafSceneErrors[id] = nil
        catalogTasks[id] = Task { [weak self] in
            guard let self else { return }
            defer {
                owner.leafLoading.remove(id)
                catalogTasks[id] = nil
            }
            do {
                let names: [String]
                var palettes = [String:[UInt32]]()
                if let list = owner.leafInfo[id]?.effects?.effectsList, !list.isEmpty {
                    names = list
                    if let catalog = try? await LeafAPI.scenes(base, token: token) {
                        palettes = catalog.palettes.filter { list.contains($0.key) }
                    }
                } else {
                    (names, palettes) = try await LeafAPI.scenes(base, token: token)
                }
                try Task.checkCancellation()
                owner.leafPalettes[id] = palettes
                owner.leafScenes[id] = names
                owner.diagnose()
            } catch {
                if !Task.isCancelled { owner.leafSceneErrors[id] = "Scene list unavailable. Try refreshing." }
            }
        }
    }
    func brightness(_ value: Double, id: String) {
        guard
            let body = try? JSONSerialization.data(withJSONObject: [
                "brightness": ["value": Int(value.rounded())]
            ])
        else { return }
        _ = schedule(id, path: "state", body: body)
    }
    @discardableResult
    func effect(_ name: String, id: String, brightness: Double? = nil, wake: Bool = true) -> Bool {
        guard owner?.leafScenes[id]?.contains(name) == true,
            let body = try? JSONSerialization.data(withJSONObject: ["select": name])
        else { return false }
        guard schedule(id, path: "effects", body: body, brightness: brightness, wake: wake) else { return false }
        owner?.cancelPendingPreset(id)
        owner?.leafPlaying[id] = name
        return true
    }
    func forget(_ id: String) {
        catalogTasks.removeValue(forKey: id)?.cancel()
        owner?.leafPalettes[id] = nil
        owner?.leafScenes[id] = nil
        owner?.leafSceneErrors[id] = nil
        owner?.leafPlaying[id] = nil
        tasks.removeValue(forKey: id)?.cancel()
        tokens[id] = nil
        denied.remove(id)
        owner?.leafInfo[id] = nil
        LeafKeychain.forget(id)
        scan()
    }
}
