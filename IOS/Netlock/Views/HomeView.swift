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

                if model.hasLoaded, !model.isAuthorized {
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
                            valueTint: model.pinSet ? Theme.accent : Theme.red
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
            HStack(alignment: .center) {
                StatusBadge(
                    text: model.score >= 100 ? "Protected" : "Needs action",
                    tint: model.score >= 100 ? Theme.accent : Theme.orange
                )
                Spacer(minLength: 0)
                MascotFace(mood: mascotMood, size: 40)
            }

            HStack(spacing: 18) {
                ScoreRing(score: model.score)

                VStack(alignment: .leading, spacing: 9) {
                    Text(model.summary)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                    ScoreProgressBar(value: model.score)
                    Text("\(model.activeLayers) of 5 layers active")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.body)
                        .contentTransition(.numericText())
                }

                Spacer(minLength: 0)
            }

            if model.setupIncomplete {
                Button {
                    showSetup = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checklist")
                        Text("Finish setup")
                        Spacer(minLength: 0)
                        Text("\(model.activeLayers) of 5")
                            .font(.system(size: 14, weight: .bold))
                            .opacity(0.85)
                    }
                }
                .buttonStyle(GlassButtonStyle())
                .accessibilityHint("Opens the setup wizard at your first unfinished step")
            }
        }
    }

    private var layersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Layers", detail: "\(model.activeLayers) of 5 on")

            LazyVGrid(columns: columns, spacing: 12) {
                layerTile(
                    .safari,
                    symbol: "hand.raised.fill",
                    title: "Adult content",
                    status: model.adultFilterOn ? "Filtering" : "Off",
                    isOn: model.adultFilterOn
                )

                layerTile(
                    .dns,
                    symbol: "lock.shield.fill",
                    title: "Filter VPN",
                    status: dnsStatus,
                    isOn: model.dnsEnabled
                )

                layerTile(
                    .safari,
                    symbol: "safari",
                    title: "Safari blocker",
                    status: model.safariEnabled == true ? "On" : "Off",
                    isOn: model.safariEnabled == true
                )

                layerTile(
                    .screenTime,
                    symbol: "lock.fill",
                    title: "Locked apps",
                    status: model.lockedAppsCount > 0 ? "\(model.lockedAppsCount) locked" : "None",
                    isOn: model.appsShielded
                )

                layerTile(
                    .screenTime,
                    symbol: "globe",
                    title: "Other browsers",
                    status: browserStatus,
                    isOn: model.browsersCovered
                )

            }
        }
    }

    private func layerTile(
        _ tab: AppTab,
        symbol: String,
        title: String,
        status: String,
        isOn: Bool
    ) -> some View {
        Button {
            openTab(tab)
        } label: {
            LayerTile(
                symbol: symbol,
                title: title,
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
        if model.filterPaused { return "Paused" }
        if model.vpnConnected { return "Bypassed" }
        if model.tunnelConnecting { return "Connecting" }
        return model.dnsEnabled ? "On" : "Off"
    }

    private var browserStatus: String {
        model.browsersFiltered ? "Filtered" : "Off"
    }
}
