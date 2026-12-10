import FamilyControls
import SwiftUI

struct HomeView: View {
    @Environment(ProtectionModel.self) private var model
    var openTab: (AppTab) -> Void = { _ in }

    @State private var showParentControls = false
    @State private var showSetup = false

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            ScreenScaffold(
                symbol: "shield.lefthalf.filled",
                title: "Protection",
                subtitle: model.summary
            ) {
                scoreCard

                if model.score < 100 {
                    Card {
                        Button {
                            showSetup = true
                        } label: {
                            CardRow(
                                symbol: "checklist",
                                title: "Finish setup",
                                value: "\(model.activeLayers) of 6"
                            )
                            .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(PressableStyle())
                        .tint(.primary)
                    }
                }

                if !model.isAuthorized {
                    warningCard(
                        title: "Screen Time access is off",
                        message: "The adult filter, app locks and browser blocking stay paused until access is turned back on."
                    ) {
                        Button("Turn On Screen Time Access") {
                            Task { await model.authorize(as: .individual) }
                        }
                        Button("Set up for a child") {
                            Task { await model.authorize(as: .child) }
                        }
                    }
                }

                if model.vpnConnected {
                    warningCard(
                        title: "Another VPN is on",
                        message: "Lookups leave through that VPN, so they never reach Netlock's filter."
                    ) {
                        Button("Take Back Filtering") {
                            Task { await model.installDNS() }
                        }
                        SettingsPathRow(target: .vpn)
                    }
                }

                layersSection

                CardGroup(
                    title: "Parent",
                    footer: "A PIN is required before protection can be turned off."
                ) {
                    Button {
                        showParentControls = true
                    } label: {
                        CardRow(
                            symbol: "person.badge.key",
                            title: "Parent PIN",
                            value: model.pinSet ? "Set" : "Not set",
                            valueTint: model.pinSet ? .green : .red
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)
                }
            }
            .refreshable { await model.reload() }
            .animation(.smooth, value: model.score)
            .sensoryFeedback(.success, trigger: model.activeLayers) { old, new in
                new > old
            }
            .sheet(isPresented: $showParentControls) {
                ParentControlsView()
            }
            .fullScreenCover(isPresented: $showSetup) {
                OnboardingView(startAtFirstIncomplete: true)
            }
            .task { await model.refresh() }
        }
    }

    // MARK: - Mascot

    // Decorative only: the companion reacts to the score but never opens setup,
    // so a stray tap can't pull the parent out of the dashboard. "Finish setup"
    // is the one way in.
    private var mascotMood: MascotFace.Mood {
        switch model.score {
        case 85...: .happy
        case 45..<85: .calm
        default: .worried
        }
    }

    // MARK: - Cards

    private var scoreCard: some View {
        Card {
            HStack {
                Spacer(minLength: 0)
                StatusBadge(
                    text: model.score >= 100 ? "Protected" : "Needs action",
                    tint: model.score >= 100 ? .green : .orange
                )
            }

            HStack(spacing: 18) {
                ScoreRing(score: model.score)

                VStack(alignment: .leading, spacing: 6) {
                    Text(model.summary)
                        .font(.subheadline.weight(.medium))
                        .contentTransition(.opacity)
                    Text("\(model.activeLayers) of 6 layers active")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }

                Spacer(minLength: 0)

                MascotFace(mood: mascotMood, size: 44)
            }
        }
    }

    private var layersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Layers", detail: "\(model.activeLayers) of 6 on")

            LazyVGrid(columns: columns, spacing: 12) {
                layerTile(
                    .safari,
                    symbol: "hand.raised.fill",
                    title: "Adult content",
                    detail: adultSubtitle,
                    status: model.adultFilterOn ? "Filtering" : "Off",
                    isOn: model.adultFilterOn
                )

                layerTile(
                    .dns,
                    symbol: "lock.shield.fill",
                    title: "Filter VPN",
                    detail: dnsSubtitle,
                    status: dnsStatus,
                    isOn: model.dnsEnabled
                )

                layerTile(
                    .safari,
                    symbol: "safari",
                    title: "Safari blocker",
                    detail: safariSubtitle,
                    status: model.safariEnabled == true ? "On" : "Off",
                    isOn: model.safariEnabled == true
                )

                layerTile(
                    .screenTime,
                    symbol: "lock.fill",
                    title: "Locked apps",
                    detail: appsSubtitle,
                    status: model.lockedAppsCount > 0 ? "\(model.lockedAppsCount) locked" : "None",
                    isOn: model.appsShielded
                )

                layerTile(
                    .screenTime,
                    symbol: "globe",
                    title: "Only Safari",
                    detail: browsersSubtitle,
                    status: model.blockedBrowsersCount > 0 ? "\(model.blockedBrowsersCount) blocked" : "None",
                    isOn: model.browsersShielded
                )

                layerTile(
                    .screenTime,
                    symbol: "shield.slash",
                    title: "VPN apps",
                    detail: vpnSubtitle,
                    status: vpnStatus,
                    isOn: model.isVPNLayerActive
                )
            }

            Text("Every value is read back from the system. Tap a tile to open the screen that controls it.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    private func layerTile(
        _ tab: AppTab,
        symbol: String,
        title: String,
        detail: String,
        status: String,
        isOn: Bool
    ) -> some View {
        Button {
            openTab(tab)
        } label: {
            LayerTile(
                symbol: symbol,
                title: title,
                detail: detail,
                status: status,
                isOn: isOn
            )
        }
        .buttonStyle(PressableStyle())
        .tint(.primary)
        .accessibilityHint("Opens the screen that controls this layer")
    }

    private func warningCard<Actions: View>(
        title: String,
        message: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        Card {
            NoticeCard(symbol: "exclamationmark.triangle.fill", title: title, message: message)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                actions()
            }
            .font(.subheadline.weight(.semibold))
        }
    }

    // MARK: - Copy

    private var dnsStatus: String {
        if model.vpnConnected { return "Bypassed" }
        if model.tunnelConnecting { return "Connecting" }
        return model.dnsEnabled ? "On" : "Off"
    }

    private var adultSubtitle: String {
        guard model.isAuthorized else { return "Needs Screen Time access" }
        return model.adultFilterOn ? "Filtering Safari and in-app browsers" : "Filtering is off"
    }

    private var dnsSubtitle: String {
        if model.vpnConnected { return "Another VPN is on" }
        guard model.dnsInstalled else { return "Not set up yet" }
        return model.dnsEnabled ? "Every app, filtered" : "Set up, not connected"
    }

    private var safariSubtitle: String {
        guard let enabled = model.safariEnabled else { return "Checking with Safari…" }
        return enabled ? "Adult and phishing sites" : "The extension is off"
    }

    private var appsSubtitle: String {
        guard model.lockedAppsCount > 0 else { return "None selected" }
        return model.appsShielded
            ? "\(model.lockedAppsCount) locked"
            : "\(model.lockedAppsCount) selected, unlocked"
    }

    private var browsersSubtitle: String {
        guard model.blockedBrowsersCount > 0 else { return "None selected" }
        return model.browsersShielded
            ? "\(model.blockedBrowsersCount) blocked"
            : "\(model.blockedBrowsersCount) selected, not blocked"
    }

    private var vpnSubtitle: String {
        if model.vpnConnected { return "Another VPN is on" }
        if !model.isAuthorized { return "Needs Screen Time access" }
        guard model.vpnAppsCount > 0 else { return "No VPN apps installed" }
        return "Remove \(model.vpnAppsCount) VPN app\(model.vpnAppsCount == 1 ? "" : "s")"
    }

    private var vpnStatus: String {
        if model.vpnConnected { return "Bypassed" }
        if !model.isAuthorized { return "Off" }
        if model.vpnAppsCount == 0 { return "None" }
        return "\(model.vpnAppsCount) installed"
    }
}
