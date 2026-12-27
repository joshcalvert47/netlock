import FamilyControls
import SwiftUI

struct DNSView: View {
    @Environment(ProtectionModel.self) private var model
    @Environment(\.openURL) private var openURL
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

                CardGroup(title: "Filter VPN") {
                    CardToggle(
                        symbol: "lock.shield.fill",
                        title: "Filter every app",
                        subtitle: model.filterPaused
                            ? "Paused"
                            : (model.dnsInstalled ? nil : "Not set up"),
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

                    Divider()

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
                        if let url = ProfileInstaller.installURL(workerURL: model.family.workerURL) {
                            openURL(url)
                        }
                    } label: {
                        CardRow(
                            symbol: "arrow.down.circle",
                            title: model.profileDNSActive ? "Reinstall DNS Profile" : "Install DNS Profile"
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)

                    Text("Opens Safari to download the profile. Then open Settings and tap Install.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                }

                                if model.vpnConnected || model.otherVPNAllowed {
                    CardGroup(title: "Other VPN") {
                        NoticeCard(
                            symbol: "exclamationmark.triangle.fill",
                            title: "Another VPN is on",
                            message: otherVPNMessage
                        )

                        Divider()

                        Button {
                            Task { await model.installDNS() }
                        } label: {
                            CardRow(
                                symbol: "arrow.clockwise",
                                title: "Reconnect Now",
                                showsChevron: false
                            )
                            .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(PressableStyle())

                        Divider()
                        SettingsPathRow(target: .vpn)
                    }
                }

                CardGroup(title: "Tailscale and other VPNs") {
                    CardToggle(
                        symbol: "arrow.triangle.branch",
                        title: "Allow other VPNs",
                        isOn: Binding(
                            get: { model.allowOtherVPN },
                            set: { value in
                                let apply = { model.setAllowOtherVPN(value) }
                                if model.pinSet {
                                    pinRequest = PINRequest(
                                        title: "Enter your parent PIN to change Allow other VPNs."
                                    ) { apply() }
                                } else {
                                    apply()
                                }
                            }
                        )
                    )

                    Divider()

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

                if model.dnsInstalled {
                    CardGroup(title: "This VPN") {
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

    private var profileDNSValue: String {
        if model.profileDNSActive { return "Active" }
        if model.filteredDNSActive { return "Tunnel in use" }
        return "Not detected"
    }

    private var otherVPNMessage: String {
        let base = model.allowOtherVPN
            ? "It can run for 1 hour."
            : "Netlock reconnects when the slot is free."
        if model.profileDNSActive {
            return base + " DNS lookups stay filtered by the DNS profile."
        }
        return base + " Traffic skips the filter until Netlock reconnects."
    }

    private var headerSubtitle: String {
        if model.profileDNSActive {
            return model.filterPaused ? "Paused · DNS profile on" : "DNS profile on"
        }
        if model.filterPaused {
            return "Paused"
        }
        if model.vpnConnected || model.otherVPNAllowed {
            return "Another VPN is on"
        }
        if model.dnsEnabled {
            return "Connected"
        }
        if model.tunnelConnecting {
            return "Connecting…"
        }
        if model.dnsInstalled {
            return "Not connected"
        }
        return "Not set up yet"
    }

    private var tunnelValue: String {
        if model.filterPaused { return "Paused" }
        if model.dnsEnabled { return "Connected" }
        if model.profileDNSActive { return "DNS profile" }
        if model.otherVPNAllowed { return "Other VPN (1 h)" }
        if model.vpnConnected { return "Other VPN" }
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
