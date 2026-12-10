import FamilyControls
import SwiftUI

struct DNSView: View {
    @Environment(ProtectionModel.self) private var model
    @State private var pinRequest: PINRequest?

    var body: some View {
        NavigationStack {
            ScreenScaffold(
                symbol: "network",
                title: "Filter VPN",
                subtitle: headerSubtitle,
                tint: .accentColor
            ) {
                if !model.isAuthorized {
                    CardGroup(
                        title: "Access",
                        footer: "Screen Time access is what lets Netlock block the other VPN apps that would take DNS away from this one."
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
                    title: "Filter VPN",
                    footer: "Netlock runs this iPhone's VPN connection, so every app's lookups go through the filter — not just Safari's. iOS allows one VPN at a time, and if another VPN app replaces this one Netlock reconnects the tunnel on its own."
                ) {
                    CardToggle(
                        symbol: "lock.shield.fill",
                        title: "Filter every app",
                        subtitle: model.dnsInstalled
                            ? "On-demand: iOS keeps it on"
                            : "Adds Netlock to Settings → VPN",
                        isOn: filterBinding
                    )

                    Divider()

                    StatusRow(
                        symbol: "bolt.horizontal",
                        title: "Tunnel",
                        value: tunnelValue,
                        isOn: model.dnsEnabled
                    )

                    StatusRow(
                        symbol: "server.rack",
                        title: "Resolver",
                        value: model.dnsProvider.name,
                        isOn: model.dnsEnabled
                    )

                    StatusRow(
                        symbol: "checkmark.seal",
                        title: "Leak check",
                        value: canaryValue,
                        isOn: model.canaryResult == .filtered
                    )

                    StatusRow(
                        symbol: "shield.slash",
                        title: "VPN apps",
                        value: vpnAppsValue,
                        isOn: model.isVPNLayerActive
                    )
                }

                if model.vpnConnected {
                    CardGroup(
                        title: "Bypassed",
                        footer: "Netlock takes DNS back as soon as its tunnel reconnects."
                    ) {
                        NoticeCard(
                            symbol: "exclamationmark.triangle.fill",
                            title: "Another VPN is on",
                            message: "While a different VPN runs, lookups leave through it and never reach the filter."
                        )

                        Divider()

                        Button {
                            Task { await model.installDNS() }
                        } label: {
                            CardRow(
                                symbol: "arrow.clockwise",
                                title: "Take Back Filtering",
                                showsChevron: false
                            )
                            .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(PressableStyle())

                        Divider()

                        SettingsPathRow(target: .vpn)
                    }
                }

                CardGroup(
                    title: "Other VPN apps",
                    footer: "VPN apps have to be removed, not just blocked: a shielded app keeps its configuration and can be switched back on. Blocking new installs in the Screen Time tab stops replacements arriving. On iOS 26.4 and later Netlock sees every installed app, not only the ones in its list."
                ) {
                    if model.detectedVPNs.isEmpty {
                        Text("None found on this iPhone.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.detectedVPNs) { app in
                            StatusRow(
                                symbol: app.symbol,
                                title: app.name,
                                value: "Remove",
                                isOn: false
                            )
                        }
                    }

                }

                if !model.events.isEmpty {
                    CardGroup(
                        title: "Tamper log",
                        footer: "Includes events the VPN extension recorded while Netlock was closed. Kept on this iPhone only; nothing is sent anywhere."
                    ) {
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

                if model.dnsInstalled {
                    CardGroup(
                        title: "This VPN",
                        footer: "Removing it stops filtering for every app until it is turned on again."
                    ) {
                        Button(role: .destructive) {
                            removeVPN()
                        } label: {
                            HStack(spacing: 12) {
                                SymbolTile(symbol: "trash", tint: .red)
                                Text("Remove filter VPN")
                                    .font(.subheadline.weight(.semibold))
                                Spacer(minLength: 8)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
            }
            .refreshable { await model.reload() }
            .pinGate($pinRequest)
            .task { await model.refresh() }
        }
    }

    // MARK: - Copy

    private var headerSubtitle: String {
        if model.vpnConnected {
            return "Another VPN has taken DNS from the filter."
        }
        if model.dnsEnabled {
            return "Connected — every app's lookups go through the filter."
        }
        if model.tunnelConnecting {
            return "Connecting…"
        }
        if model.dnsInstalled {
            return "Set up, but not connected."
        }
        return "Not set up yet."
    }

    private var tunnelValue: String {
        if model.dnsEnabled { return "Connected" }
        if model.tunnelConnecting { return "Connecting" }
        return model.dnsInstalled ? "Off" : "Not set up"
    }

    /// The canary's answer, not the tunnel's: it looks up hosts only Netlock's
    /// blocklist refuses, so a refusal proves the filter answered.
    private var canaryValue: String {
        switch model.canaryResult {
        case .filtered?: return "Confirmed"
        case .leaking?: return "Bypassed"
        default: return "Not tested"
        }
    }

    private var vpnAppsValue: String {
        if !model.isAuthorized { return "Needs access" }
        guard !model.detectedVPNs.isEmpty else { return "None installed" }
        return "\(model.detectedVPNs.count) to remove"
    }

    // MARK: - Actions

    private var filterBinding: Binding<Bool> {
        Binding(
            get: { model.dnsInstalled },
            set: { value in
                if !value, model.pinSet {
                    pinRequest = PINRequest(
                        title: "Enter your parent PIN to turn off the filter VPN."
                    ) {
                        await model.setFilterVPN(false)
                    }
                    return
                }
                Task { await model.setFilterVPN(value) }
            }
        )
    }

    private func removeVPN() {
        guard model.pinSet else {
            Task { await model.removeDNS() }
            return
        }
        pinRequest = PINRequest(
            title: "Enter your parent PIN to remove the filter VPN."
        ) { await model.removeDNS() }
    }
}
