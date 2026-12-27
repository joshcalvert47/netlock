import FamilyControls
import SwiftUI

/// The DNS screen. The filter VPN is hidden from the app: the DNS profile is
/// the DNS layer, and this screen installs and checks it.
struct DNSView: View {
    @Environment(ProtectionModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScreenScaffold(
                symbol: "network",
                title: "DNS",
                subtitle: headerSubtitle,
                tint: .accentColor
            ) {
                if !model.isAuthorized {
                    CardGroup(title: "Access") {
                        Button {
                            Task { await model.authorize(as: .individual) }
                        } label: {
                            CardRow(symbol: "checkmark.shield", title: "Allow Screen Time Access")
                        }
                        .buttonStyle(PressableStyle())
                        .tint(.primary)
                    }
                }

                CardGroup(title: "DNS profile") {
                    StatusRow(
                        symbol: "checkmark.shield",
                        title: "DNS profile",
                        value: profileDNSValue,
                        isOn: model.profileDNSActive
                    )

                    Divider()

                    StatusRow(
                        symbol: "checkmark.seal",
                        title: "Leak check",
                        value: canaryValue,
                        isOn: model.canaryResult == .filtered
                    )

                    Divider()

                    Button {
                        model.noteDNSProfileInstallRequested()
                        model.syncProfileRules()
                        if let url = ProfileInstaller.installURL(workerURL: model.family.workerURL) {
                            openURL(url)
                        }
                    } label: {
                        CardRow(
                            symbol: "arrow.down.circle",
                            title: model.dnsProfileConfirmed ? "Reinstall DNS profile" : "Install DNS profile"
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)

                    Divider()

                    Button {
                        Task { await model.verifyDNSProfile() }
                    } label: {
                        CardRow(
                            symbol: "arrow.clockwise",
                            title: "Check DNS profile now",
                            showsChevron: false
                        )
                        .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(model.isWorking)

                    Text("Opens Safari to download the profile. Then open Settings and tap Install. The profile blocks adult sites, your blocked sites and words, and stays on without a VPN.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let until = model.otherVPNUntil, until > .now {
                    CardGroup(title: "Other VPN") {
                        NoticeCard(
                            symbol: "exclamationmark.triangle.fill",
                            title: "Another VPN is on",
                            message: "DNS lookups stay filtered only if that VPN does not set its own DNS server."
                        )
                    }
                }

                if !model.events.isEmpty {
                    CardGroup(title: "Tamper log") {
                        ForEach(Array(model.events.prefix(5))) { event in
                            HStack(spacing: 12) {
                                SymbolTile(symbol: "exclamationmark.triangle", tint: .orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(event.detail)
                                        .font(.subheadline)
                                    Text(event.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                            }
                        }

                        Divider()

                        Button("Clear log") {
                            model.clearTamperLog()
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                }
            }
            .refreshable { await model.reload() }
            .task { await model.refresh() }
        }
    }

    // MARK: - Copy

    private var profileDNSValue: String {
        if model.profileDNSActive { return "Active" }
        if model.dnsProfileSeen {
            return model.dnsEnabled ? "Installed" : "Not active"
        }
        if model.dnsProfileInstallRequested { return "Not confirmed" }
        return "Not installed"
    }

    private var headerSubtitle: String {
        if model.profileDNSActive {
            return "DNS profile on"
        }
        if model.dnsProfileSeen {
            return "Not active"
        }
        if model.dnsProfileInstallRequested {
            return "Not confirmed"
        }
        return "Not set up yet"
    }

    /// The canary's answer: a refusal of the leak-check hosts proves the
    /// Netlock resolver answered. It runs while the profile uses the Worker's
    /// DNS endpoint.
    private var canaryValue: String {
        switch model.canaryResult {
        case .filtered?: return "Confirmed"
        case .leaking?: return "Bypassed"
        default: return "Not tested"
        }
    }
}
