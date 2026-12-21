import Foundation

// Read the two formats used by earlier Amaran Mini releases without changing their preferences.
struct LegacyPreset: Decodable {
    let brightness: Int
    let temp: Int

    static func load(_ defaults: UserDefaults) -> [LegacyPreset] {
        if let data = defaults.data(forKey: "presets.v2"),
            let items = try? JSONDecoder().decode([LegacyPreset].self, from: data)
        {
            return items
        }
        let pairs = defaults.array(forKey: "looks") as? [[Int]] ?? [[10, 3000], [35, 4300], [65, 5600]]
        return pairs.compactMap { pair in
            guard pair.count == 2 else { return nil }
            return LegacyPreset(brightness: pair[0], temp: pair[1])
        }
    }
}
