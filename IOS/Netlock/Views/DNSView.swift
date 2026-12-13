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
                        footer: "Screen Time access is what lets Netlock lock apps, filter browsers and lock the phone when the tunnel drops."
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
                    footer: "Netlock runs this iPhone's VPN connection, so every app's lookups go through the filter — not just Safari's. iOS allows one VPN at a time, which is why it also stops another VPN from taking DNS while it runs."
                ) {
                    CardToggle(
                        symbol: "lock.shield.fill",
                        title: "Filter every app",
                        subtitle: model.filterPaused
                            ? "Paused: another VPN can run now"
                            : (model.dnsInstalled
                                ? "On-demand: iOS keeps it on"
                                : "Adds Netlock to Settings → VPN"),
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
                    title: "Tailscale and other VPNs",
                    footer: "iOS runs one VPN at a time, so Netlock and a tailnet cannot both connect. Pause the filter first, then start the other VPN: the tailnet works and nothing is filtered or locked while the pause lasts. The parent PIN is needed to pause; turning filtering back on needs no PIN."
                ) {
                    if model.filterPaused {
                        StatusRow(
                            symbol: "pause.circle.fill",
                            title: "Filter paused",
                            value: "Off",
                            isOn: false
                        )

                        Divider()

                        Button {
                            Task { await model.resumeFilter() }
                        } label: {
                            CardRow(
                                symbol: "play.circle",
                                title: "Resume filtering",
                                showsChevron: false
                            )
                            .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(model.isWorking)
                    } else {
                        Button {
                            pauseVPN()
                        } label: {
                            CardRow(
                                symbol: "pause.circle",
                                title: "Pause filter for another VPN",
                                showsChevron: false
                            )
                            .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(!model.dnsInstalled || model.isWorking)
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
        if model.filterPaused {
            return "Paused so another VPN can run. Nothing is filtered."
        }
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
        if model.filterPaused { return "Paused" }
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

    // MARK: - Actions

    private var filterBinding: Binding<Bool> {
        Binding(
            get: { model.dnsInstalled && !model.filterPaused },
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

    private func pauseVPN() {
        guard model.pinSet else {
            Task { await model.pauseFilter() }
            return
        }
        pinRequest = PINRequest(
            title: "Enter your parent PIN to pause filtering for another VPN."
        ) { await model.pauseFilter() }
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
