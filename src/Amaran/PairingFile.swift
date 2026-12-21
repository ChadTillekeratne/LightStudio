import AppKit
import UniformTypeIdentifiers

@MainActor enum PairingFile {
    static func notice(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "amaran pairing"
        alert.informativeText = message
        alert.runModal()
    }

    static func prompt(_ light: Controller, exporting: Bool) {
        NSApp.activate(ignoringOtherApps: true)
        let panel: NSSavePanel = exporting ? NSSavePanel() : NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "lspair") ?? .data]
        panel.title = exporting ? "Export amaran pairing" : "Import amaran pairing"
        if exporting { panel.nameFieldStringValue = "LightStudio.lspair" }
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let alert = NSAlert()
        alert.messageText = panel.title
        alert.informativeText = exporting
            ? "This file grants control of your amaran network. Use it on one other Mac only. Choose a unique password of at least 12 characters and share it separately."
            : "Import only a file made for this Mac. Existing amaran pairings will be preserved."
        let fields = NSStackView()
        fields.orientation = .vertical
        fields.spacing = 8
        fields.frame = NSRect(x: 0, y: 0, width: 300, height: exporting ? 60 : 28)
        let password = NSSecureTextField()
        let confirm = NSSecureTextField()
        password.placeholderString = "Password"
        confirm.placeholderString = "Confirm password"
        for field in exporting ? [password, confirm] : [password] {
            field.widthAnchor.constraint(equalToConstant: 300).isActive = true
            fields.addArrangedSubview(field)
        }
        alert.accessoryView = fields
        alert.addButton(withTitle: exporting ? "Export" : "Import")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = password
        while alert.runModal() == .alertFirstButtonReturn {
            if exporting && (password.stringValue.count < 12 || password.stringValue != confirm.stringValue) {
                alert.informativeText = "Enter matching passwords of at least 12 characters."
                continue
            }
            light.bridge?.transfer(password: password.stringValue, url: url, exporting: exporting)
            break
        }
    }
}
