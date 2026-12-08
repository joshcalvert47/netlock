import SwiftUI

struct SafariView: View {
    @Environment(ProtectionModel.self) private var model
    @State private var pinRequest: PINRequest?

    var body: some View {
        NavigationStack {
            ScreenScaffold(
                symbol: "safari",
                title: "Safari",
                subtitle: headerSubtitle,
                tint: .accentColor
            ) {
                CardGroup(
                    title: "Blocker",
                    footer: "Rules are bundled with the app and updated with each release. Browsers without this extension are blocked on the Screen Time tab."
                ) {
                    CardToggle(
                        symbol: "hand.raised.fill",
                        title: "Adult content",
                        subtitle: "Safari and in-app browsers",
                        isOn: adultFilterBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    if SystemSettings.canOpenSafariExtensions {
                        Button {
                            SystemSettings.openSafariExtensions()
                        } label: {
                            CardRow(symbol: "safari", title: "Open Safari Settings")
                        }
                        .buttonStyle(PressableStyle())
                        .tint(.primary)

                        Divider()
                    }

                    SettingsPathRow(target: .safariExtension)
                }

                if model.safariEnabled == false, model.isAuthorized {
                    CardGroup(
                        title: "Switch locked?",
                        footer: "Turn Netlock's Screen Time access off, toggle the extension, then grant access again."
                    ) {
                        NoticeCard(
                            symbol: "lock.fill",
                            title: "Safari greys this out",
                            message: "An app holding Screen Time access blocks Safari's extension switches."
                        )

                        Divider()

                        SettingsPathRow(target: .screenTime)
                    }
                }
            }
            .refreshable { await model.reload() }
            .pinGate($pinRequest)
            .task { await model.refresh() }
        }
    }

    private var adultFilterBinding: Binding<Bool> {
        Binding(
            get: { model.adultFilterOn },
            set: { value in
                guard !value, model.pinSet else {
                    Task { await model.setAdultFilter(value) }
                    return
                }
                pinRequest = PINRequest(
                    title: "Enter your parent PIN to turn off adult content filtering."
                ) {
                    await model.setAdultFilter(value)
                }
            }
        )
    }

    private var headerSubtitle: String {
        switch model.safariEnabled {
        case true:
            "Filtering adult and phishing sites in Safari and in-app browsers."
        case false:
            "The extension is off, so Safari is unfiltered."
        case nil:
            "Checking with Safari…"
        }
    }
}
