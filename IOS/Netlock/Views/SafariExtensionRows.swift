import SwiftUI

/// Shows whether both Netlock Safari extensions are switched on. Each row that
/// is off gets its own button that opens that extension's page in Safari
/// settings.
struct SafariExtensionRows: View {
    @Environment(ProtectionModel.self) private var model

    var body: some View {
        StatusRow(
            symbol: "hand.raised.fill",
            title: "Adult content blocker",
            value: label(model.safariEnabled),
            isOn: model.safariEnabled,
            actionTitle: actionTitle(model.safariEnabled),
            action: action(for: SafariBlockerController.identifier)
        )

        Divider()

        StatusRow(
            symbol: "eye.slash.fill",
            title: "Skin filter",
            value: label(model.skinExtensionEnabled),
            isOn: model.skinExtensionEnabled,
            actionTitle: actionTitle(model.skinExtensionEnabled),
            action: action(for: SafariBlockerController.skinIdentifier)
        )

    }

    /// Shown only when the extension is known to be off and the OS can open
    /// its settings page.
    private func actionTitle(_ enabled: Bool?) -> String? {
        guard enabled == false, SystemSettings.canOpenSafariExtensions else { return nil }
        return "Turn On"
    }

    private func action(for identifier: String) -> (() -> Void)? {
        guard SystemSettings.canOpenSafariExtensions else { return nil }
        return { SystemSettings.openSafariExtensions(for: identifier) }
    }

    private func label(_ enabled: Bool?) -> String {
        switch enabled {
        case true: "On"
        case false: "Off"
        case nil: "Unknown"
        }
    }
}
