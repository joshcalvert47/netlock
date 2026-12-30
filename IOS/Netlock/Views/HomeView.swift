import FamilyControls
import Foundation
import SwiftUI

struct HomeView: View {
    @Environment(ProtectionModel.self) private var model
    var openTab: (AppTab) -> Void = { _ in }
    /// True on a linked child phone when the parent set "Only parent changes
    /// settings": the page is a read-only summary and has no controls.
    var parentLocked: Bool = false
    /// True in the owner's child-view preview: no setup wizard over the tabs.
    var previewMode: Bool = false

    private var locked: Bool {
        parentLocked || (model.parentOnlySettings && model.family.linked)
    }

    @State private var showSetup = false
    @State private var showPauseOptions = false
    @State private var pinRequest: PINRequest?

    var body: some View {
        NavigationStack {
            ScreenScaffold(
                symbol: "shield.lefthalf.filled",
                title: "Protection",
                subtitle: "\(model.activeLayers) of 5 layers active"
            ) {
                scoreCard
                    .cardEntrance(index: 0)

                Group {
                    if model.hasLoaded, !model.isAuthorized {
                        warningCard(
                            title: "Screen Time access is off",
                            message: "The adult filter, app locks and Safari blocking stay paused until access is turned back on."
                        ) {
                            if !locked {
                                Button("Turn On Screen Time Access") {
                                    Task { await model.authorize(as: .individual) }
                                }
                            }
                        }
                    }
                }
                .cardEntrance(index: 1)

                Group {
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
                            }
                        }
                    }
                }
                .cardEntrance(index: 2)

                if !locked {
                    pauseCard
                        .cardEntrance(index: 3)
                }

                if !locked || model.focusActive {
                    focusCard
                        .cardEntrance(index: 4)
                }

                dailyGoalCard
                    .cardEntrance(index: 4)

                timeLeftCard
                    .cardEntrance(index: 4)

                layersSection
                    .cardEntrance(index: 5)

                if locked {
                    lockedSummary
                        .cardEntrance(index: 6)
                }

                weeklyCard
                    .cardEntrance(index: 7)

                weekReportCard
                    .cardEntrance(index: 7)
            }
            .refreshable { await model.reload() }
            .pinGate($pinRequest)
            .animation(.smooth, value: model.score)
            .sensoryFeedback(.success, trigger: model.activeLayers) { old, new in
                new > old
            }
            .fullScreenCover(isPresented: $showSetup) {
                OnboardingView(startAtFirstIncomplete: true)
            }
            .task { await model.refresh() }
            .task(id: model.focusUntil) {
                guard let until = model.focusUntil, until > .now else { return }
                try? await Task.sleep(for: .seconds(until.timeIntervalSinceNow))
                guard !Task.isCancelled else { return }
                model.refreshFocusState()
            }
        }
    }

    // MARK: - Focus and daily goal

    private var focusCard: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let until = model.focusUntil
            let active = until.map { $0 > context.date } ?? false
            let seconds = active ? max(0, Int((until ?? context.date).timeIntervalSince(context.date).rounded(.up))) : 0
            CardGroup(
                title: "Focus mode",
                footer: active
                    ? "Phone, FaceTime, Messages and Netlock stay open. Other apps are blocked until the timer ends."
                    : "Start a 30-minute homework session. Phone, FaceTime, Messages and Netlock stay open."
            ) {
                if active {
                    StatusRow(
                        symbol: "timer",
                        title: "Focus timer",
                        value: focusCountdown(seconds),
                        isOn: true
                    )
                    if !locked {
                        Divider()
                        Button {
                            model.endFocus()
                        } label: {
                            Label("End Focus", systemImage: "xmark.circle")
                        }
                        .buttonStyle(GlassButtonStyle(prominent: false))
                    }
                } else if !locked {
                    Button {
                        model.startFocus(minutes: 30)
                    } label: {
                        Label("Start 30-Minute Focus", systemImage: "timer")
                    }
                    .buttonStyle(GlassButtonStyle())
                }
            }
        }
    }

    private func focusCountdown(_ seconds: Int) -> String {
        String(format: "%d:%02d left", seconds / 60, seconds % 60)
    }

    private var dailyGoalCard: some View {
        let goal = NetlockShared.dailyGoalMinutes
        return CardGroup(
            title: "Daily goal",
            footer: "Your goal is saved on this phone. iPhone does not share total screen time with Netlock, so check Screen Time to compare your day."
        ) {
            StatusRow(
                symbol: "target",
                title: "Screen time goal",
                value: "\(goal) min a day",
                isOn: nil
            )
            Divider()
            Text("Today's used screen time is not available on iPhone. Change your goal in Settings.")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.body)
                .fixedSize(horizontal: false, vertical: true)
            if model.family.linked, model.dailyLimitMinutes > 0, !locked {
                Divider()
                Button {
                    Task { _ = await model.family.requestMoreTime(model: model) }
                } label: {
                    Label(
                        model.family.isAskingMoreTime ? "Sending…" : "Ask for 15 More Minutes",
                        systemImage: "clock.badge.plus"
                    )
                }
                .buttonStyle(GlassButtonStyle(prominent: false))
                .disabled(model.family.isAskingMoreTime)
            }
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
            HStack(spacing: 18) {
                ScoreRing(score: model.score)

                Text(model.summary)
                    .font(.system(.body, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)

                Spacer(minLength: 0)

                MascotFace(mood: mascotMood, size: 40)
            }

            if model.setupIncomplete && !locked && !previewMode {
                Button {
                    showSetup = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checklist")
                        Text("Finish setup")
                        Spacer(minLength: 0)
                        Text("\(model.activeLayers) of 5")
                            .font(.system(.subheadline, weight: .bold))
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
                            .font(.system(.caption2, weight: .bold))
                            .foregroundStyle(Theme.body)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Capsule()
                            .fill(Theme.accent.opacity(day.blocked > 0 ? 1 : 0.2))
                            .frame(height: max(6, 64 * CGFloat(day.blocked) / CGFloat(maxBlocked)))
                        Text(day.label)
                            .font(.system(.caption2, weight: .semibold))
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
                title: "Blocked today",
                value: "\(model.weekly.last?.blocked ?? 0)",
                isOn: nil
            )

            Divider()

            StatusRow(
                symbol: "calendar",
                title: "Blocked this week",
                value: "\(total)",
                isOn: nil
            )
        }
    }

    /// The child's own week: days inside the daily limit and focus sessions.
    /// Kept on this phone only.
    private var weekReportCard: some View {
        let days = model.weekActivity
        let focusMinutes = days.reduce(0) { $0 + $1.focusMinutes }
        let focusSessions = days.reduce(0) { $0 + $1.focusSessions }
        let metDays = days.filter { $0.goalMet }.count
        let hasLimit = days.contains { $0.limitMinutes > 0 }
        let goal = NetlockShared.dailyGoalMinutes

        return CardGroup(
            title: "Your week",
            footer: "A day counts when a daily limit is set and you stay under it. Focus time is the time you chose to focus. Kept on this phone only."
        ) {
            HStack(alignment: .center, spacing: 8) {
                ForEach(days) { day in
                    VStack(spacing: 6) {
                        Image(systemName: daySymbol(day))
                            .font(.system(.body, weight: .semibold))
                            .foregroundStyle(dayColor(day))
                        Text(day.label)
                            .font(.system(.caption2, weight: .semibold))
                            .foregroundStyle(Theme.body)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(dayAccessibility(day))
                }
            }

            Divider()

            StatusRow(
                symbol: "target",
                title: "Screen time goal",
                value: "\(goal) min a day",
                isOn: nil
            )

            Divider()

            StatusRow(
                symbol: "checkmark.seal.fill",
                title: "Days inside the limit",
                value: hasLimit ? "\(metDays) of 7" : "No limit set",
                isOn: metDays > 0
            )

            Divider()

            StatusRow(
                symbol: "timer",
                title: "Focus this week",
                value: focusSessions > 0
                    ? "\(focusMinutes) min, \(focusSessions) \(focusSessions == 1 ? "session" : "sessions")"
                    : "None yet",
                isOn: nil
            )

            if model.weekGoalStreak > 0 {
                Divider()

                StatusRow(
                    symbol: "flame.fill",
                    title: "Goal streak",
                    value: "\(model.weekGoalStreak) \(model.weekGoalStreak == 1 ? "day" : "days") in a row",
                    isOn: true
                )
            }
        }
    }

    private func daySymbol(_ day: NetlockShared.DayPlan) -> String {
        if day.goalMet { return "checkmark.circle.fill" }
        if day.limitMinutes > 0 { return "xmark.circle" }
        return "minus.circle"
    }

    private func dayColor(_ day: NetlockShared.DayPlan) -> Color {
        if day.goalMet { return Theme.accent }
        if day.limitMinutes > 0 { return Theme.red }
        return Theme.body.opacity(0.5)
    }

    private func dayAccessibility(_ day: NetlockShared.DayPlan) -> String {
        if day.goalMet { return "\(day.label): inside the daily limit" }
        if day.limitMinutes > 0 { return "\(day.label): daily limit reached" }
        return "\(day.label): no daily limit"
    }

    /// One pause action for every timed restriction: app limits, schedules and
    /// quiet hours. It lives here, not in the Blockers tab.
    private var pauseCard: some View {
        Card {
            if let until = model.restrictionsPausedUntil, until > .now {
                StatusRow(
                    symbol: "pause.circle.fill",
                    title: "Protection paused",
                    value: pauseEndLabel(until),
                    isOn: false
                )
                Button {
                    model.resumeRestrictions()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                        Text("Resume protection")
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(GlassButtonStyle())
            } else {
                Button {
                    showPauseOptions = true
                } label: {
                    CardRow(
                        symbol: "pause.circle",
                        title: "Pause protection",
                        showsChevron: false
                    )
                }
                .buttonStyle(PressableStyle())
                .tint(.primary)
                .accessibilityHint("Pauses app limits, schedules and quiet hours for a set time")
            }
        }
        .confirmationDialog(
            "Pause protection",
            isPresented: $showPauseOptions,
            titleVisibility: .visible
        ) {
            Button("15 minutes") { pauseProtection(for: 15 * 60) }
            Button("30 minutes") { pauseProtection(for: 30 * 60) }
            Button("1 hour") { pauseProtection(for: 60 * 60) }
            Button("Until I resume") { pauseProtection(for: nil) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("App limits, schedules and quiet hours stop until the pause ends.")
        }
    }

    private func pauseProtection(for duration: TimeInterval?) {
        let apply = { model.pauseRestrictions(for: duration) }
        if model.pinSet {
            pinRequest = PINRequest(
                title: "Enter your parent PIN to pause protection."
            ) {
                apply()
            }
        } else {
            apply()
        }
    }

    private func pauseEndLabel(_ until: Date) -> String {
        if until.timeIntervalSinceNow > 365 * 86_400 { return "Until you resume" }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: until)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return String(format: "Until %02d:%02d", minute / 60, minute % 60)
    }

    /// Time left today on limited apps, and the current app schedule.
    @ViewBuilder
    private var timeLeftCard: some View {
        let scheduled = model.limitScheduleSelection.applicationTokens.count
            + model.limitScheduleSelection.categoryTokens.count
        let hasSchedule = model.limitScheduleOn && scheduled > 0
        if !model.limitRules.isEmpty || hasSchedule {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                CardGroup(
                    title: "Time left today",
                    footer: "Limits reset at midnight."
                ) {
                    let reached = NetlockShared.limitReachedIDs
                    ForEach(model.limitRules) { rule in
                        let hit = reached.contains(rule.id.uuidString)
                        StatusRow(
                            symbol: "hourglass",
                            title: rule.appCount == 1 ? "1 item" : "\(rule.appCount) items",
                            value: hit ? "Limit reached for today" : "\(rule.minutes) min a day",
                            isOn: !hit
                        )
                        Divider()
                    }
                    if hasSchedule {
                        let status = scheduleLeft(now: context.date)
                        StatusRow(
                            symbol: "calendar.badge.clock",
                            title: "App schedule",
                            value: status.text,
                            isOn: status.active
                        )
                    }
                }
            }
        }
    }

    private func scheduleLeft(now: Date) -> (text: String, active: Bool) {
        let start = model.limitScheduleStart
        let end = model.limitScheduleEnd
        guard start != end else { return ("Off", false) }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: now)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let active = start < end
            ? (minute >= start && minute < end)
            : (minute >= start || minute < end)
        let diff = active ? (end - minute + 1440) % 1440 : (start - minute + 1440) % 1440
        let wait = diff == 0 ? 1440 : diff
        if active {
            return ("Blocked now · ends in \(durationLabel(wait))", true)
        }
        return ("\(timeRange(start, end)) · starts in \(durationLabel(wait))", false)
    }

    private func durationLabel(_ minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        if rest == 0 { return hours == 1 ? "1 hour" : "\(hours) hours" }
        return "\(hours) h \(rest) min"
    }

    private var layersSection: some View {
        CardGroup(
            title: "Layers",
            footer: "Tap a layer to open its settings."
        ) {
            layerRow(
                .dns,
                symbol: "lock.shield.fill",
                title: "Shield",
                status: dnsStatus,
                isOn: model.dnsProtected
            )
            Divider()
            layerRow(
                .blockers,
                symbol: "hand.raised.fill",
                title: "Adult content",
                status: model.adultFilterOn ? "Filtering" : "Off",
                isOn: model.adultFilterOn
            )
            Divider()
            layerRow(
                .blockers,
                symbol: "dice.fill",
                title: "Gambling",
                status: model.gamblingFilterOn ? "Filtering" : "Off",
                isOn: model.gamblingFilterOn
            )
            Divider()
            layerRow(
                .blockers,
                symbol: "lock.fill",
                title: "Locked apps",
                status: model.lockedAppsCount > 0 ? "\(model.lockedAppsCount) locked" : "None",
                isOn: model.appsShielded
            )
            Divider()
            layerRow(
                .blockers,
                symbol: "nosign",
                title: "Sites and words",
                status: sitesWordsStatus,
                isOn: !model.blockedDomains.isEmpty || !model.userKeywords.isEmpty
            )
        }
    }

    private var sitesWordsStatus: String {
        let sites = model.blockedDomains.count
        let words = model.userKeywords.count
        if sites == 0 && words == 0 { return "None" }
        return "\(sites) sites, \(words) words"
    }

    /// One layer as a row that opens the screen that controls it.
    @ViewBuilder
    private func layerRow(
        _ tab: AppTab,
        symbol: String,
        title: String,
        status: String,
        isOn: Bool
    ) -> some View {
        let tint: Color = isOn ? Theme.accent : Theme.orange
        if locked {
            CardRow(
                symbol: symbol,
                tint: tint,
                title: title,
                value: status,
                valueTint: tint,
                showsChevron: false
            )
        } else {
            Button {
                openTab(tab)
            } label: {
                CardRow(
                    symbol: symbol,
                    tint: tint,
                    title: title,
                    value: status,
                    valueTint: tint,
                    showsChevron: true
                )
            }
            .buttonStyle(PressableStyle())
            .tint(.primary)
            .accessibilityHint("Opens the screen that controls this layer")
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
                    symbol: "dice.fill",
                    title: "Gambling",
                    value: model.gamblingFilterOn ? "On" : "Off",
                    isOn: model.gamblingFilterOn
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
                        title: "Limits",
                        value: "None",
                        isOn: nil
                    )
                } else {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(model.limitRules) { rule in
                            StatusRow(
                                symbol: "hourglass",
                                title: rule.appCount == 1 ? "1 item" : "\(rule.appCount) items",
                                value: "\(rule.minutes) min a day",
                                isOn: nil
                            )
                            Divider()
                        }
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
                    title: "Shield",
                    value: model.dnsProtected ? "On" : "Off",
                    isOn: model.dnsProtected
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
        if model.dnsProtected { return "On" }
        if model.tunnelConnecting { return "Connecting" }
        return "Off"
    }

}
