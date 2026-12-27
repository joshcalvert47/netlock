import FamilyControls
import SwiftUI

/// The Shield screen. The filter VPN is the shield: it carries every app's
/// lookup, so a blocked site fails in every app. This screen shows the shield,
/// turns it on, and lends the VPN slot to another app for one hour when needed.
struct DNSView: View {
    @Environment(ProtectionModel.self) private var model

    @State private var pinRequest: PINRequest?
    @State private var confirmBorrow = false

    var body: some View {
        NavigationStack {
            ScreenScaffold(
                symbol: "lock.shield.fill",
                title: "Shield",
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

                shieldCard
                    .cardEntrance(index: 0)

                otherVPNCard
                    .cardEntrance(index: 1)

                howItWorksCard
                    .cardEntrance(index: 2)

                if !model.events.isEmpty {
                    tamperCard
                        .cardEntrance(index: 3)
                }
            }
            .refreshable { await model.reload() }
            .task { await model.refresh() }
            .pinGate($pinRequest)
            .confirmationDialog(
                "Turn the shield off for one hour?",
                isPresented: $confirmBorrow,
                titleVisibility: .visible
            ) {
                Button("Turn off for 1 hour") {
                    gate("Enter your parent PIN to turn the shield off for one hour.") {
                        await model.borrowVPNForOtherApp(hours: 1)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Another VPN can use the VPN slot. Netlock turns its own shield back on by itself when the hour ends.")
            }
        }
    }

    // MARK: - Cards

    /// The shield itself: one switch, one proof, one action.
    private var shieldCard: some View {
        CardGroup(
            title: "Filter VPN",
            footer: "Every app's lookups go through the shield, so blocked sites and words fail everywhere. All lists stay on this iPhone."
        ) {
            StatusRow(
                symbol: "lock.shield.fill",
                title: "Shield",
                value: shieldValue,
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
                    symbol: model.dnsEnabled ? "arrow.clockwise" : "lock.shield",
                    title: model.dnsEnabled ? "Reconnect shield" : "Turn shield on",
                    showsChevron: false
                )
                .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(PressableStyle())
            .tint(.primary)
            .disabled(model.isWorking)

            if model.dnsEnabled {
                Divider()

                BorrowButton(
                    title: "Turn shield off for 1 hour",
                    symbol: "hourglass"
                ) {
                    confirmBorrow = true
                }
                .disabled(model.isWorking)
            }
        }
    }

    /// The one-hour loan of the VPN slot, and how it ends.
    @ViewBuilder
    private var otherVPNCard: some View {
        CardGroup(
            title: "Another VPN",
            footer: "Netlock needs the one VPN slot. To use another VPN, lend the slot for one hour: Netlock gets the slot back on its own when the hour ends."
        ) {
            if let until = model.otherVPNBorrowUntil, until > .now {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = max(0, Int(until.timeIntervalSince(context.date).rounded(.up)))
                    StatusRow(
                        symbol: "hourglass",
                        title: "Shield off",
                        value: "Back on in \(countdown(left))",
                        isOn: false
                    )
                }

                Divider()

                Button {
                    Task { await model.endOtherVPNBorrow() }
                } label: {
                    CardRow(
                        symbol: "play.fill",
                        title: "Turn the shield on now",
                        showsChevron: false
                    )
                    .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(PressableStyle())
                .tint(.primary)
                .disabled(model.isWorking)
            } else {
                if model.vpnConnected {
                    NoticeCard(
                        symbol: "exclamationmark.triangle.fill",
                        title: "Another VPN is on",
                        message: model.allowOtherVPN
                            ? "Netlock lets it run for 1 hour, then puts the shield back on."
                            : "Netlock is taking the VPN slot back now."
                    )
                    Divider()
                }

                BorrowButton(title: "Lend the VPN slot for 1 hour", symbol: "arrow.left.arrow.right") {
                    confirmBorrow = true
                }
                .disabled(model.isWorking || !model.dnsEnabled)

                if !model.dnsEnabled {
                    Text("Turn the shield on first.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if model.allowOtherVPN {
                    Divider()

                    StatusRow(
                        symbol: "person.2.fill",
                        title: "Your parent allows other VPNs",
                        value: "1 hour",
                        isOn: nil
                    )
                }
            }
        }
    }

    /// What the shield covers, in three short lines. No controls here: this is
    /// the explanation, so the switch above stays the only thing to learn.
    private var howItWorksCard: some View {
        CardGroup(title: "What the shield does") {
            explainRow(
                symbol: "network",
                title: "Filters every app",
                detail: "Blocked sites and words fail in Safari, in apps and in games."
            )
            Divider()
            explainRow(
                symbol: "iphone",
                title: "Stays on this phone",
                detail: "No server and no account. The lists live on the iPhone."
            )
            Divider()
            explainRow(
                symbol: "arrow.clockwise",
                title: "Comes back by itself",
                detail: "If iOS or another VPN turns the shield off, Netlock puts it back on."
            )

            if !model.dnsInstalled {
                Divider()
                NoticeCard(
                    symbol: "exclamationmark.triangle.fill",
                    title: "Shield is not set up",
                    message: "Turn the shield on to add the Netlock VPN. iOS asks once for permission."
                )
            }
        }
    }

    private var tamperCard: some View {
        CardGroup(title: "Recent changes") {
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

            Button("Clear list") {
                model.clearTamperLog()
            }
            .font(.subheadline.weight(.semibold))
        }
    }

    private func explainRow(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            SymbolTile(symbol: symbol, tint: .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    /// Runs the PIN prompt when a PIN is set, then the action.
    private func gate(_ title: String, action: @escaping () async -> Void) {
        guard model.pinSet else {
            Task { await action() }
            return
        }
        pinRequest = PINRequest(title: title) { await action() }
    }

    // MARK: - Copy

    private var shieldValue: String {
        if model.dnsEnabled { return "On" }
        if model.tunnelConnecting { return "Connecting" }
        if model.otherVPNAllowed { return "Off for now" }
        if model.dnsInstalled { return "Off" }
        return "Not set up"
    }

    private var headerSubtitle: String {
        if model.dnsEnabled { return "Every app is filtered" }
        if model.tunnelConnecting { return "Connecting" }
        if let until = model.otherVPNBorrowUntil, until > .now { return "Off until another VPN is done" }
        if model.vpnConnected || model.otherVPNAllowed { return "Another VPN is on" }
        return "Shield is off"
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

    private func countdown(_ seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let rest = seconds % 60
        if hours > 0 { return "\(hours) h \(minutes) min" }
        if minutes > 0 { return "\(minutes) min \(rest) s" }
        return "\(rest) s"
    }
}

/// A row that starts an action, drawn like the other card rows so the screen
/// has one row shape instead of a pile of mixed buttons.
private struct BorrowButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CardRow(symbol: symbol, title: title, showsChevron: false)
                .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(PressableStyle())
        .tint(.primary)
    }
}
