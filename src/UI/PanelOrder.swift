import SwiftUI

enum PanelSection: String, CaseIterable {
    case scenes, devices
    static let key = "panel.sectionOrder"
    static let prefix = "lightstudio-panel/"
    static func order(_ saved: String) -> [Self] {
        var result = [Self]()
        for section in saved.split(separator: ",").compactMap({ Self(rawValue: String($0)) }) + allCases {
            if !result.contains(section) { result.append(section) }
        }
        return result
    }

    func moved(_ payload: String, in saved: String) -> String? {
        var list = Self.order(saved)
        guard payload.hasPrefix(Self.prefix),
            let source = Self(rawValue: String(payload.dropFirst(Self.prefix.count))),
            source != self, let from = list.firstIndex(of: source), let to = list.firstIndex(of: self)
        else { return nil }
        list.remove(at: from)
        list.insert(source, at: to)
        return list.map(\.rawValue).joined(separator: ",")
    }
}

struct PanelTitle: View {
    let section: PanelSection
    private var title: String {
        switch section {
        case .scenes: return "Scenes"
        case .devices: return "Devices"
        }
    }

    var body: some View {
        Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
            .frame(height: 22).contentShape(Rectangle())
            .help("Click to expand or collapse. Drag the name onto another heading to reorder.")
            .draggable(PanelSection.prefix + section.rawValue) {
                Text(title).font(.headline).padding(8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
            }
    }
}

struct PanelHeader<Content: View>: View {
    let section: PanelSection
    @ViewBuilder let content: () -> Content
    @AppStorage(PanelSection.key) private var saved = ""
    private var targeted = SwiftUI.State(initialValue: false)

    var body: some View {
        HStack(spacing: 6) {
            content()
        }
        .contentShape(Rectangle())
        .background(
            Color.accentColor.opacity(targeted.wrappedValue ? 0.18 : 0), in: RoundedRectangle(cornerRadius: 6)
        )
        .dropDestination(for: String.self) { items, _ in
            guard let payload = items.first, let updated = section.moved(payload, in: saved) else {
                return false
            }
            withAnimation(.easeInOut(duration: 0.18)) { saved = updated }
            return true
        } isTargeted: {
            targeted.wrappedValue = $0
        }
    }
}
