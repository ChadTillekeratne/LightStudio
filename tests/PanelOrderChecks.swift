import Foundation

@main struct PanelOrderChecks {
    static func main() throws {
        let suite = "LightStudio.PanelOrderChecks." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = PanelSection.key
        let prefix = PanelSection.prefix
        precondition(PanelSection.order("") == [.scenes, .devices])
        precondition(PanelSection.order("presets,devices,devices,other,scenes") == [.devices, .scenes])
        precondition(PanelSection.devices.moved("lightstudio/preset", in: "") == nil)
        precondition(PanelSection.devices.moved(prefix + "devices", in: "") == nil)
        for source in PanelSection.allCases {
            for (index, target) in PanelSection.allCases.enumerated() where source != target {
                let saved = target.moved(prefix + source.rawValue, in: "")
                defaults.set(saved, forKey: key)
                let restored = PanelSection.order(UserDefaults(suiteName: suite)!.string(forKey: key)!)
                precondition(restored[index] == source)
                precondition(restored.filter { $0 != source } == PanelSection.allCases.filter { $0 != source })
            }
        }
        print("Panel section moves and saved order passed")
    }
}
