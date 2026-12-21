import Foundation

@main struct MigrationChecks {
    static func main() {
        let suite = "LightStudioTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set([[12, 3800], [31], [67, 5600]], forKey: "looks")
        precondition(LegacyPreset.load(defaults).map(\.brightness) == [12, 67])
        defaults.set(Data(#"[{"brightness":17,"temp":4100}]"#.utf8), forKey: "presets.v2")
        precondition(LegacyPreset.load(defaults).map(\.temp) == [4100])
        defaults.set(Data("[]".utf8), forKey: "presets.v2")
        precondition(LegacyPreset.load(defaults).isEmpty)
        print("Legacy preset migration passed")
    }
}
