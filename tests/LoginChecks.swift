import ServiceManagement

@main struct Checks {
    @MainActor static func main() {
        var state = SMAppService.Status.notRegistered
        var changes = [Bool]()
        let setting = LoginSetting(
            current: { state },
            change: { on in
                changes.append(on)
                state = on ? .enabled : .notRegistered
            })
        setting.set(true)
        setting.set(true)
        precondition(setting.status == .enabled)
        setting.set(false)
        precondition(setting.status == .notRegistered)
        state = .requiresApproval
        setting.set(true)
        precondition(setting.status == .requiresApproval && changes == [true, false])
        state = .enabled
        setting.refresh()
        precondition(setting.status == .enabled)
        enum Failure: Error { case unavailable }
        let failed = LoginSetting(current: { .notRegistered }, change: { _ in throw Failure.unavailable })
        failed.set(true)
        precondition(failed.failure != nil && failed.status == .notRegistered)
        print("Login toggle tests passed")
    }
}
