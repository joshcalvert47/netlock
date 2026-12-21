import FamilyControls
import SwiftUI

struct HomeView: View {
    @Environment(ProtectionModel.self) private var model
    var openTab: (AppTab) -> Void = { _ in }
    /// True on a linked child phone when the parent set "Only parent changes
    /// settings": the page is a read-only summary and has no controls.
    var parentLocked: Bool = false

    private var locked: Bool {
        parentLocked || (model.parentOnlySettings && model.family.linked)
    }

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
                        message: "The adult filter, app locks and Safari blocking stay paused until access is turned back on."
                    ) {
                        if !locked {
                            Button("Turn On Screen Time Access") {
                                Task { await model.authorize(as: .individual) }
                            }
                            Button("Set up for a child") {
                                Task { await model.authorize(as: .child) }
                            }
                        }
                    }
                }

                if model.vpnConnected || model.otherVPNAllowed {
                    warningCard(
                        title: "Another VPN is on",
                        message: model.allowOtherVPN
                            ? "Netlock lets it run for 1 hour, then reconnects the filter."
                            : "Netlock is reconnecting the filter."
                    ) {
                        if !locked {
                            Button("Reconnect Now") {
                                Task { await model.installDNS() }
                            }
                            SettingsPathRow(target: .vpn)
                        }
                    }
                }

                layersSection

                if locked {
                    lockedSummary
                }

                weeklyCard

                if !locked {
                    CardGroup(
                        title: "Parent",
                        footer: "A PIN is required before protection can be turned off."
                    ) {
                        Button {
                            openTab(.settings)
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
            }
            .refreshable { await model.reload() }
            .animation(.smooth, value: model.score)
            .sensoryFeedback(.success, trigger: model.activeLayers) { old, new in
                new > old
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

            if model.setupIncomplete && !locked {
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

    /// Last seven days of filter traffic, drawn as one bar per day.
    private var weeklyCard: some View {
        let maxBlocked = max(model.weekly.map(\.blocked).max() ?? 0, 1)
        let total = model.weekly.reduce(0) { $0 + $1.blocked }

        return CardGroup(
            title: "Last 7 days",
            footer: "Blocked requests per day. Kept on this phone only."
        ) {
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(model.weekly) { day in
                    VStack(spacing: 6) {
                        Text("\(day.blocked)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.body)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Capsule()
                            .fill(Theme.accent.opacity(day.blocked > 0 ? 1 : 0.2))
                            .frame(height: max(6, 64 * CGFloat(day.blocked) / CGFloat(maxBlocked)))
                        Text(day.label)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.body)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(day.label): \(day.blocked) blocked, \(day.queries) lookups")
                }
            }
            .frame(height: 108, alignment: .bottom)

            Divider()

            StatusRow(
                symbol: "hand.raised.fill",
                title: "Blocked this week",
                value: "\(total)",
                isOn: nil
            )
        }
    }

    private var layersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Layers", detail: "\(model.activeLayers) of 5 on")

            LazyVGrid(columns: columns, spacing: 12) {
                layerTile(
                    .dns,
                    symbol: "lock.shield.fill",
                    title: "Filter VPN",
                    status: dnsStatus,
                    isOn: model.dnsEnabled
                )

                layerTile(
                    .blockers,
                    symbol: "hand.raised.fill",
                    title: "Adult content",
                    status: model.adultFilterOn ? "Filtering" : "Off",
                    isOn: model.adultFilterOn
                )

                layerTile(
                    .blockers,
                    symbol: "safari",
                    title: "Safari blocker",
                    status: model.safariExtensionsOff
                        ? "Extension off"
                        : (model.safariEnabled == true ? "On" : "Off"),
                    isOn: model.safariEnabled == true && !model.safariExtensionsOff
                )

                layerTile(
                    .blockers,
                    symbol: "lock.fill",
                    title: "Locked apps",
                    status: model.lockedAppsCount > 0 ? "\(model.lockedAppsCount) locked" : "None",
                    isOn: model.appsShielded
                )

                layerTile(
                    .blockers,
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
        Group {
            if locked {
                LayerTile(
                    symbol: symbol,
                    title: title,
                    status: status,
                    isOn: isOn
                )
            } else {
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
        }
    }

    // MARK: - Read-only summary (parent-only mode)

    /// What is blocked, the time limits and the phone's status, with nothing to
    /// tap. Shown instead of the Parent card when a parent locked this phone.
    private var lockedSummary: some View {
        Group {
            CardGroup(
                title: "What is blocked",
                footer: "Set by your parent phone."
            ) {
                StatusRow(
                    symbol: "hand.raised.fill",
                    title: "Adult content",
                    value: model.adultFilterOn ? "On" : "Off",
                    isOn: model.adultFilterOn
                )
                Divider()
                StatusRow(
                    symbol: "nosign",
                    title: "Blocked sites",
                    value: "\(model.blockedDomains.count)"
                )
                Divider()
                StatusRow(
                    symbol: "text.badge.xmark",
                    title: "Blocked words",
                    value: "\(model.userKeywords.count)"
                )
                Divider()
                StatusRow(
                    symbol: "lock.fill",
                    title: "Locked apps",
                    value: model.lockedAppsCount > 0 ? "\(model.lockedAppsCount)" : "None",
                    isOn: model.lockedAppsCount > 0
                )
            }

            CardGroup(
                title: "Time limits",
                footer: "Limits reset at midnight."
            ) {
                if model.limitRules.isEmpty {
                    StatusRow(
                        symbol: "hourglass",
                        title: "App time limits",
                        value: "None",
                        isOn: nil
                    )
                } else {
                    ForEach(model.limitRules) { rule in
                        StatusRow(
                            symbol: "hourglass",
                            title: rule.appCount == 1 ? "1 app" : "\(rule.appCount) apps",
                            value: "\(rule.minutes) min a day",
                            isOn: nil
                        )
                        Divider()
                    }
                }
                StatusRow(
                    symbol: "calendar.badge.clock",
                    title: "App schedule",
                    value: model.limitScheduleOn
                        ? timeRange(model.limitScheduleStart, model.limitScheduleEnd)
                        : "Off",
                    isOn: model.limitScheduleOn
                )
                Divider()
                StatusRow(
                    symbol: "moon.fill",
                    title: "Quiet hours",
                    value: model.bedtimeOn
                        ? timeRange(model.bedtimeStart, model.bedtimeEnd)
                        : "Off",
                    isOn: model.bedtimeOn
                )
                Divider()
                StatusRow(
                    symbol: "timer",
                    title: "Daily device limit",
                    value: model.dailyLimitMinutes > 0 ? "\(model.dailyLimitMinutes) min a day" : "Off",
                    isOn: model.dailyLimitMinutes > 0
                )
            }

            CardGroup(
                title: "Permissions and status",
                footer: "Only your parent phone can change these."
            ) {
                StatusRow(
                    symbol: "hourglass.circle",
                    title: "Screen Time access",
                    value: model.isAuthorized ? "On" : "Off",
                    isOn: model.isAuthorized
                )
                Divider()
                StatusRow(
                    symbol: "lock.shield.fill",
                    title: "Filter VPN",
                    value: model.dnsEnabled ? "On" : "Off",
                    isOn: model.dnsEnabled
                )
                Divider()
                StatusRow(
                    symbol: "person.2.fill",
                    title: "Parent phone",
                    value: model.family.parentName ?? "Linked",
                    isOn: true
                )
                Divider()
                StatusRow(
                    symbol: "key.fill",
                    title: "Parent PIN",
                    value: model.pinSet ? "Set" : "Not set",
                    isOn: model.pinSet
                )
            }
        }
    }

    private func timeRange(_ start: Int, _ end: Int) -> String {
        String(format: "%02d:%02d–%02d:%02d", start / 60, start % 60, end / 60, end % 60)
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
        if model.vpnConnected || model.otherVPNAllowed { return "Other VPN" }
        if model.tunnelConnecting { return "Connecting" }
        return model.dnsEnabled ? "On" : "Off"
    }

    private var browserStatus: String {
        model.browsersFiltered ? "Filtered" : "Off"
    }
}
