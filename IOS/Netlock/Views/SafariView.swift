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
                    title: "Safari extensions",
                    footer: model.safariExtensionsOff
                        ? "Turn on both extensions in Safari. Set each one to Allow on All Websites."
                        : "Both extensions are on. In Safari settings, set each one to Allow on All Websites."
                ) {
                    SafariExtensionRows()
                }

                CardGroup(
                    title: "Filters",
                    footer: "Protects Safari and in-app browsers."
                ) {
                    CardToggle(
                        symbol: "hand.raised.fill",
                        title: "Adult content",
                        subtitle: "Safari and in-app browsers",
                        isOn: adultFilterBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    CardToggle(
                        symbol: "eye.slash.fill",
                        title: "Skin filter",
                        subtitle: "Covers skin in grey",
                        isOn: skinFilterBinding,
                        isEnabled: model.isAuthorized
                    )
                }

                if model.safariExtensionsOff, model.isAuthorized {
                    CardGroup(
                        title: "Switch locked?",
                        footer: "Turn off Screen Time access, turn the extension on, then allow access again."
                    ) {
                        NoticeCard(
                            symbol: "lock.fill",
                            title: "Safari greys this out",
                            message: "Screen Time access locks the Safari extension switches."
                        )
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

    private var skinFilterBinding: Binding<Bool> {
        Binding(
            get: { model.skinFilterOn },
            set: { value in
                guard !value, model.pinSet else {
                    model.setSkinFilter(value)
                    return
                }
                pinRequest = PINRequest(
                    title: "Enter your parent PIN to turn off the skin filter."
                ) {
                    model.setSkinFilter(value)
                }
            }
        )
    }

    private var headerSubtitle: String {
        if model.safariExtensionsOff {
            return "A Netlock Safari extension is off."
        }
        return switch model.safariEnabled {
        case true:
            "Filtering adult sites, phishing sites and skin in images."
        case false:
            "The extension is off, so Safari is unfiltered."
        case nil:
            "Checking with Safari…"
        }
    }
}
