import FamilyControls
import SwiftUI

/// The DNS screen. The filter VPN is the DNS layer: it carries every app's
/// lookup, so a blocked site fails in every app. This screen shows that filter
/// and turns it on.
struct DNSView: View {
    @Environment(ProtectionModel.self) private var model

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

                CardGroup(title: "DNS filter") {
                    StatusRow(
                        symbol: "lock.shield.fill",
                        title: "Filter VPN",
                        value: vpnValue,
                        isOn: model.dnsEnabled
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
                        Task { await model.installDNS() }
                    } label: {
                        CardRow(
                            symbol: "lock.shield",
                            title: model.dnsEnabled ? "Reconnect filter VPN" : "Turn On Filter VPN"
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)
                    .disabled(model.isWorking)

                    Divider()

                    Button {
                        Task { await model.refresh() }
                    } label: {
                        CardRow(
                            symbol: "arrow.clockwise",
                            title: "Check now",
                            showsChevron: false
                        )
                        .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(model.isRefreshing)

                    Text("Every app's DNS goes through the filter VPN, so blocked sites fail everywhere. Blocked sites and words stay on this phone. iOS asks once for permission to add Netlock under VPN settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let until = model.otherVPNUntil, until > .now {
                    CardGroup(title: "Other VPN") {
                        NoticeCard(
                            symbol: "exclamationmark.triangle.fill",
                            title: "Another VPN is on",
                            message: "Lookups leave through it, so nothing is filtered until Netlock takes the VPN slot back."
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

    private var vpnValue: String {
        if model.dnsEnabled { return "On" }
        if model.tunnelConnecting { return "Connecting" }
        if model.dnsInstalled { return "Off" }
        return "Not set up"
    }

    private var headerSubtitle: String {
        if model.dnsEnabled { return "Filter VPN on" }
        if model.filterPaused { return "Paused" }
        if model.vpnConnected || model.otherVPNAllowed { return "Other VPN is on" }
        return "Not on"
    }

    /// The canary's answer: a refusal of the leak-check hosts proves a Netlock
    /// filter answered, whatever the VPN status says.
    private var canaryValue: String {
        switch model.canaryResult {
        case .filtered?: return "Confirmed"
        case .leaking?: return "Bypassed"
        default: return "Not tested"
        }
    }
}
