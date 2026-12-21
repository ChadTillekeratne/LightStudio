import ServiceManagement
import SwiftUI

@MainActor
final class LoginSetting: ObservableObject {
    @Published private(set) var status: SMAppService.Status
    @Published private(set) var failure: String?
    private let current: () -> SMAppService.Status
    private let change: (Bool) throws -> Void

    init(
        current: @escaping () -> SMAppService.Status = { SMAppService.mainApp.status },
        change: @escaping (Bool) throws -> Void = { enabled in
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        }
    ) {
        self.current = current
        self.change = change
        status = current()
    }

    func refresh() {
        status = current()
        failure = nil
    }

    func set(_ enabled: Bool) {
        refresh()
        if enabled && status == .requiresApproval { return }
        guard enabled != (status == .enabled) else { return }
        do { try change(enabled) } catch { failure = error.localizedDescription }
        status = current()
    }
}

struct LoginControl: View {
    @StateObject private var setting = LoginSetting()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(
                "Start at login",
                isOn: Binding(
                    get: { setting.status == .enabled },
                    set: { enabled in
                        setting.set(enabled)
                        if enabled && setting.status == .requiresApproval {
                            SMAppService.openSystemSettingsLoginItems()
                        }
                    }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.small)
            .help("Launch LightStudio automatically when you sign in to macOS")
            if setting.status == .requiresApproval || setting.failure != nil {
                Text(setting.failure ?? "Allow LightStudio in Login Items.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                    .buttonStyle(.link)
            }
        }
        .onAppear { setting.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            setting.refresh()
        }
    }
}
