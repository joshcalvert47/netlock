import FamilyControls
import SwiftUI

struct DNSView: View {
    @Environment(ProtectionModel.self) private var model
    @State private var pinRequest: PINRequest?

    var body: some View {
        NavigationStack {
            ScreenScaffold(
                symbol: "network",
                title: "DNS",
                subtitle: headerSubtitle,
                tint: .accentColor
            ) {
                if !model.isAuthorized {
                    CardGroup(
                        title: "Access",
                        footer: "DNS protection needs Screen Time access so it can block VPN apps that would bypass it."
                    ) {
                        Button {
                            Task { await model.authorize(as: .individual) }
                        } label: {
                            CardRow(symbol: "checkmark.shield", title: "Allow Screen Time Access")
                        }
                        .buttonStyle(PressableStyle())
                        .tint(.primary)
                    }
                }

                CardGroup(
                    title: "Filtering resolver",
                    footer: "Every lookup is encrypted and filtered at the resolver, so it can't be swapped for an unfiltered one by accident."
                ) {
                    HStack(alignment: .top, spacing: 12) {
                        SymbolTile(symbol: "server.rack")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.dnsProvider.name)
                                .font(.subheadline.weight(.semibold))
                            Text(model.dnsProvider.detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                CardGroup(
                    title: "Profile",
                    footer: "Filters every app's domain lookups, not just browsers."
                ) {
                    if model.dnsInstalled {
                        StatusRow(
                            symbol: "checkmark.seal",
                            title: "Profile",
                            value: "Installed",
                            isOn: true
                        )
                        StatusRow(
                            symbol: "bolt.horizontal",
                            title: "Filtering",
                            value: filterValue,
                            isOn: model.dnsEnabled && !model.vpnConnected
                        )

                        SettingsPathRow(target: .dns)

                        Divider()

                        Button(role: .destructive) {
                            removeDNS()
                        } label: {
                            HStack(spacing: 12) {
                                SymbolTile(symbol: "trash", tint: .red)
                                Text("Remove profile")
                                    .font(.subheadline.weight(.semibold))
                                Spacer(minLength: 8)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                    } else {
                        Button {
                            Task { await model.installDNS() }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.down.circle")
                                Text("Install DNS profile")
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                        }
                        .setupButton(prominent: true)
                        .disabled(!model.isAuthorized)
                    }
                }

                if model.vpnConnected {
                    CardGroup(
                        title: "Bypassed",
                        footer: "Filtering starts again when the VPN is turned off."
                    ) {
                        NoticeCard(
                            symbol: "exclamationmark.triangle.fill",
                            title: "A VPN is connected",
                            message: "A connected VPN uses its own DNS servers, so filtering stops working until it is turned off."
                        )

                        Divider()

                        SettingsPathRow(target: .vpn)
                    }
                }
            }
            .refreshable { await model.reload() }
            .pinGate($pinRequest)
            .task { await model.refresh() }
        }
    }

    private var filterValue: String {
        if model.vpnConnected { return "Bypassed" }
        return model.dnsEnabled ? "Active" : "Inactive"
    }

    private var headerSubtitle: String {
        if !model.isAuthorized {
            return "Needs Screen Time access before anything can be installed."
        }
        if model.vpnConnected {
            return "A VPN is taking DNS away from the filter."
        }
        if model.dnsInstalled && model.dnsEnabled {
            return "Every app's lookups go to \(model.dnsProvider.name)."
        }
        if model.dnsInstalled {
            return "Installed, but switched off in Settings."
        }
        return "No profile installed yet."
    }

    private func removeDNS() {
        guard model.pinSet else {
            Task { await model.removeDNS() }
            return
        }
        pinRequest = PINRequest(
            title: "Enter your parent PIN to remove DNS protection."
        ) { await model.removeDNS() }
    }
}
