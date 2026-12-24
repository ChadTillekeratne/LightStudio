import Foundation
import Security

enum LeafAPI {
    static func identifier(host: String, hardware: String?) -> String {
        guard let key = hardware?.lowercased(), key.count == 16, key.allSatisfy({ $0.isHexDigit }) else {
            return "leaf:" + host.lowercased()
        }
        // Preserve existing Keychain IDs derived from older MAC-based Bonjour hostnames.
        return key.hasPrefix("0000") ? "leaf:" + key.dropFirst(4) + ".local." : "leaf:eui:" + key
    }

    struct Catalog: Decodable {
        struct Animation: Decodable {
            let animName: String
            let colors: [UInt32]
            enum CodingKeys: String, CodingKey { case animName, hexPalette }
            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                animName = try fields.decode(String.self, forKey: .animName)
                let hex = (try? fields.decode([String].self, forKey: .hexPalette)) ?? []
                colors = hex.compactMap { value in
                    let code = value.hasPrefix("#") ? value.dropFirst() : value[...]
                    return code.count == 6 ? UInt32(code, radix: 16) : nil
                }
            }
        }
        let animations: [Animation]
    }

    static func scenes(_ base: URL, token: String) async throws -> (
        names: [String], palettes: [String: [UInt32]]
    ) {
        let query = try JSONSerialization.data(withJSONObject: ["write": ["command": "requestAll"]])
        let data = try await request(base, token: token, path: "effects", body: query)
        let catalog = try JSONDecoder().decode(Catalog.self, from: data)
        var palettes = [String: [UInt32]]()
        for animation in catalog.animations where !animation.colors.isEmpty {
            palettes[animation.animName] = animation.colors
        }
        let names = Array(Set(catalog.animations.map(\.animName).filter { !$0.isEmpty })).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
        return (names, palettes)
    }
    static func selectedScene(_ base: URL, token: String) async throws -> String {
        let data = try await request(base, token: token, path: "effects/select")
        return (try? JSONDecoder().decode(String.self, from: data))
            ?? String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    struct Pair: Decodable { let auth_token: String }
    struct Info: Decodable {
        struct Value<T: Decodable>: Decodable {
            let value: T
            let min, max: Int?
        }
        struct State: Decodable {
            let on: Value<Bool>
            let brightness: Value<Int>
            let hue, sat, ct: Value<Int>?
            let colorMode: String?
        }
        struct Effects: Decodable {
            let effectsList: [String]?
            let select: String?
        }
        let state: State
        let effects: Effects?
        var range: ClosedRange<Double> {
            let low = max(1000, state.ct?.min ?? 1200)
            let high = min(10000, state.ct?.max ?? 6500)
            return low < high ? Double(low)...Double(high) : 1200...6500
        }
        func look(_ previous: Look) -> Look {
            var l = previous
            l.brightness = Double(max(0, min(100, state.brightness.value)))
            l.scene = nil
            l.tint = 0
            if state.colorMode == "hs", let h = state.hue, let s = state.sat {
                l.rgb = true
                l.hue = Double(max(0, min(360, h.value)))
                l.saturation = Double(max(0, min(100, s.value)))
            } else if let t = state.ct, state.colorMode != "effect" {
                l.rgb = false
                l.temp = min(range.upperBound, max(range.lowerBound, Double(t.value)))
            }
            return l
        }
    }
    static func payload(_ command: Command, info: Info?) -> [String: Any]? {
        switch command {
        case .power(let on): return ["on": ["value": on]]
        case .light(let l):
            guard l.scene == nil else { return nil }
            var fields = ["brightness": ["value": max(1, min(100, Int(l.brightness.rounded())))]]
            if l.rgb {
                guard info == nil || info?.state.hue != nil else { return nil }
                fields["hue"] = ["value": Int(l.hue.rounded()) % 360]
                fields["sat"] = ["value": Int(l.saturation.rounded())]
            } else if info == nil || info?.state.ct != nil {
                let range = info?.range ?? 1200...6500
                fields["ct"] = ["value": Int(max(range.lowerBound, min(range.upperBound, l.temp)))]
            }
            return fields
        }
    }
    static func validToken(_ token: String) -> Bool {
        (1...256).contains(token.utf8.count)
            && token.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
                    || $0 == 95
            }
    }
    enum Failure: Error { case denied, unavailable, keychain, invalidToken, pairingDenied(Int) }
    final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) { completionHandler(nil) }
    }
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 6
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.connectionProxyDictionary = [:]
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()
    static func request(_ base: URL, token: String? = nil, path: String = "", body: Data? = nil) async throws
        -> Data
    {
        guard token.map(validToken) ?? true else { throw Failure.denied }
        var url = base.appendingPathComponent(token ?? "new")
        if !path.isEmpty {
            url.appendPathComponent(path)
        } else if token != nil {
            url.appendPathComponent("", isDirectory: true)
        }
        var request = URLRequest(url: url)
        request.httpMethod = token == nil ? "POST" : body == nil ? "GET" : "PUT"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw Failure.unavailable }
        if status == 401 || status == 403 {
            if token == nil { throw Failure.pairingDenied(status) }
            throw Failure.denied
        }
        guard (200..<300).contains(status) else { throw Failure.unavailable }
        return data
    }
}

enum LeafKeychain {
    static func query(_ id: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "LightStudio Nanoleaf",
            kSecAttrAccount as String: id,
        ]
    }
    static func save(_ token: String, id: String) throws {
        let key = query(id)
        let attributes = [kSecValueData as String: Data(token.utf8)]
        let result = SecItemAdd(key.merging(attributes) { _, v in v } as CFDictionary, nil)
        if result == errSecDuplicateItem {
            guard SecItemUpdate(key as CFDictionary, attributes as CFDictionary) == errSecSuccess else {
                throw LeafAPI.Failure.keychain
            }
        } else if result != errSecSuccess {
            throw LeafAPI.Failure.keychain
        }
    }
    static func load(_ id: String) -> String? {
        var key = query(id)
        key[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(key as CFDictionary, &item) == errSecSuccess, let data = item as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func forget(_ id: String) { SecItemDelete(query(id) as CFDictionary) }
}
