import SwiftUI

/// A site request to review on its own screen, opened from a notification or
/// an alert row.
struct RequestTarget: Identifiable, Equatable {
    let childId: String
    let requestId: String
    var id: String { childId + "|" + requestId }
}

/// What an alert row or notification opens: the allow or deny screen for a
/// site request, or the accept or decline screen for a change request.
enum ParentReviewTarget: Identifiable, Equatable {
    case site(childId: String, requestId: String)
    case change(childId: String, eventId: String)

    var id: String {
        switch self {
        case .site(let childId, let requestId): "site|" + childId + "|" + requestId
        case .change(let childId, let eventId): "change|" + childId + "|" + eventId
        }
    }
}

enum AllowDuration: String, CaseIterable, Identifiable {
    case thirtyMinutes
    case oneHour
    case oneDay
    case oneWeek
    case always

    var id: String { rawValue }

    var label: String {
        switch self {
        case .thirtyMinutes: "30 minutes"
        case .oneHour: "1 hour"
        case .oneDay: "1 day"
        case .oneWeek: "1 week"
        case .always: "Always"
        }
    }

    var seconds: TimeInterval? {
        switch self {
        case .thirtyMinutes: 30 * 60
        case .oneHour: 60 * 60
        case .oneDay: 24 * 60 * 60
        case .oneWeek: 7 * 24 * 60 * 60
        case .always: nil
        }
    }
}

struct ChildDetailView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let childId: String

    @State private var draft = ChildSettings.defaults
    @State private var didLoad = false
    @State private var pendingSaves = 0
    @State private var newSite = ""
    @State private var newAllow = ""
    @State private var allowDuration: AllowDuration = .oneDay
    @State private var nameDraft = ""
    @State private var showUnlink = false
    @State private var answeringId: String?
    @State private var promptRequest: ChildRequest?
    @State private var reviewRequest: ChildRequest?
    @State private var newKeyword = ""
    @State private var showPinChange = false
    @State private var newPin = ""
    @State private var activityQuery = ""
    @State private var limitQuery = ""
    @State private var showLimitPicker = false
    @State private var showResetLimits = false
    @State private var showSaveBackup = false
    @State private var backupName = ""
    @State private var confirmRestoreBackup: SettingsBackup?
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var appMeta = AppMetadataStore.shared

    private var child: ChildRecord? { model.child(childId) }

    private var isSaving: Bool { pendingSaves > 0 }

    var body: some View {
        Group {
            if let child {
                content(child)
            } else {
                ParentDetailScaffold(
                    symbol: "iphone.slash",
                    title: "Child",
                    subtitle: "Not linked",
                    onRefresh: nil
                ) {
                    ParentCard {
                        ParentNoticeCard(
                            symbol: "iphone.slash",
                            tint: ParentTheme.orange,
                            title: "Child not found",
                            message: "This child is no longer linked to this parent phone."
                        )
                    }
                }
            }
        }
        .task {
            if let child, !didLoad {
                draft = child.settings
                nameDraft = child.name
                didLoad = true
            }
            await model.refresh()
            model.markViewed(childId: childId)
            presentPendingRequest()
        }
        .onReceive(NotificationCenter.default.publisher(for: .parentOpenChild)) { _ in
            Task {
                await model.refresh(silent: true)
                presentPendingRequest()
            }
        }
        .onChange(of: child?.eventList) { _, _ in
            model.markViewed(childId: childId)
        }
        .onChange(of: child?.settings) { _, newValue in
            guard pendingSaves == 0, let newValue, newValue != draft else { return }
            draft = newValue
        }
        .onChange(of: child?.name) { _, newValue in
            if let newValue, newValue != nameDraft {
                nameDraft = newValue
            }
        }
        .onChange(of: newPin) { _, value in
            let digits = String(value.filter(\.isNumber).prefix(6))
            if digits != value { newPin = digits }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private func content(_ child: ChildRecord) -> some View {
        ParentDetailScaffold(
            symbol: "iphone",
            title: child.name,
            subtitle: child.status.stateText,
            tint: statusTint(child.status),
            isRefreshing: model.isRefreshing || isSaving,
            onRefresh: { Task { await model.refresh() } }
        ) {
            statusSection(child)
                .parentEntrance(0, appeared: appeared, reduceMotion: reduceMotion)
            weeklyReportSection(child)
                .parentEntrance(1, appeared: appeared, reduceMotion: reduceMotion)
            requestsSection(child)
                .parentEntrance(2, appeared: appeared, reduceMotion: reduceMotion)
            protectionSection(child)
                .parentEntrance(3, appeared: appeared, reduceMotion: reduceMotion)
            blockingSection(child)
                .parentEntrance(4, appeared: appeared, reduceMotion: reduceMotion)
            timeLimitsSection(child)
                .parentEntrance(5, appeared: appeared, reduceMotion: reduceMotion)
            schedulesSection(child)
                .parentEntrance(6, appeared: appeared, reduceMotion: reduceMotion)
            deviceProtectionSection
                .parentEntrance(7, appeared: appeared, reduceMotion: reduceMotion)
            childPinSection
                .parentEntrance(8, appeared: appeared, reduceMotion: reduceMotion)
            backupSection(child)
                .parentEntrance(9, appeared: appeared, reduceMotion: reduceMotion)
            activitySection(child)
                .parentEntrance(10, appeared: appeared, reduceMotion: reduceMotion)
            thisChildSection(child)
                .parentEntrance(11, appeared: appeared, reduceMotion: reduceMotion)

            if let message = model.message {
                ParentCard {
                    Text(message)
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(ParentTheme.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear { appeared = true }
        .refreshable { await model.refresh() }
        .fullScreenCover(item: $reviewRequest) { request in
            RequestReviewView(childId: childId, requestId: request.id)
        }
        .confirmationDialog(
            promptRequest.map { "Allow \($0.domain)?" } ?? "Site request",
            isPresented: Binding(
                get: { promptRequest != nil },
                set: { if !$0 { promptRequest = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let request = promptRequest {
                Button("Allow for 30 minutes") { answerPrompt(request, allow: true, minutes: 30) }
                Button("Allow for 1 hour") { answerPrompt(request, allow: true, minutes: 60) }
                Button("Allow for 1 day") { answerPrompt(request, allow: true, minutes: 24 * 60) }
                Button("Allow for 1 week") { answerPrompt(request, allow: true, minutes: 7 * 24 * 60) }
                Button("Allow always") { answerPrompt(request, allow: true, minutes: nil) }
                Button("Deny", role: .destructive) { answerPrompt(request, allow: false, minutes: nil) }
                Button("Cancel", role: .cancel) { promptRequest = nil }
            }
        } message: {
            if let request = promptRequest {
                Text(request.note.map { "Your child says: \($0)" } ?? "Your child asked to open this site.")
            }
        }
        .confirmationDialog(
            "Unlink \(child.name)?",
            isPresented: $showUnlink,
            titleVisibility: .visible
        ) {
            Button("Unlink", role: .destructive) {
                Task {
                    if await model.unlink(childId: childId) {
                        dismiss()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The child phone stops syncing with this parent phone. Its filter keeps working with the settings already applied.")
        }
        .alert("Change Child PIN", isPresented: $showPinChange) {
            TextField("6-digit PIN", text: $newPin)
                .keyboardType(.numberPad)
            Button("Save") {
                let pin = newPin
                Task {
                    if await model.setChildPin(childId: childId, pin: pin) {
                        newPin = ""
                    }
                }
            }
            .disabled(newPin.count != 6)
            Button("Cancel", role: .cancel) {
                newPin = ""
            }
        } message: {
            Text("Enter a new 6-digit PIN for \(child.name). The child phone applies it on its next sync. Use this if the child forgot the PIN.")
        }
        .confirmationDialog(
            "Turn off all limits?",
            isPresented: $showResetLimits,
            titleVisibility: .visible
        ) {
            Button("Turn off all limits", role: .destructive) { resetLimits() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Clears the daily screen time limit, app limits, the app schedule and Quiet hours. Blocked apps, sites and words stay. Changes apply when the child phone next syncs.")
        }
        .alert("Save settings backup", isPresented: $showSaveBackup) {
            TextField("Backup name", text: $backupName)
            Button("Save") {
                let name = backupName
                backupName = ""
                Task { _ = await model.saveBackup(childId: childId, name: name) }
            }
            Button("Cancel", role: .cancel) {
                backupName = ""
            }
        } message: {
            Text("Saves a copy of this child's current settings. The last 5 backups are kept.")
        }
        .confirmationDialog(
            confirmRestoreBackup.map { "Restore \($0.name)?" } ?? "Restore backup",
            isPresented: Binding(
                get: { confirmRestoreBackup != nil },
                set: { if !$0 { confirmRestoreBackup = nil } }
            ),
            titleVisibility: .visible,
            presenting: confirmRestoreBackup
        ) { backup in
            Button("Restore Backup", role: .destructive) {
                confirmRestoreBackup = nil
                Task {
                    if await model.restoreBackup(childId: childId, backupId: backup.id),
                       let restored = model.child(childId)?.settings {
                        draft = restored
                    }
                }
            }
            Button("Cancel", role: .cancel) { confirmRestoreBackup = nil }
        } message: { backup in
            Text("Restores \(backup.name) from \(backup.dateText). The child phone applies it on its next sync.")
        }
    }

    /// Clears every time limit and schedule in the local draft. The parent still
    /// taps Save, and blocked apps, sites and words are left alone.
    private func resetLimits() {
        set { settings in
            settings.dailyLimit = 0
            settings.appLimits = []
            settings.scheduleOn = false
            settings.scheduleApps = []
            settings.extraSchedules = []
            settings.quietOn = false
        }
        showLimitPicker = false
        limitQuery = ""
    }

    /// Sets a new parent PIN on the child phone from this parent app.
    private var childPinSection: some View {
        ParentCardGroup(
            title: "Parent PIN on the child phone",
            footer: "The child phone asks for this PIN when someone tries to change protected settings. The new PIN applies when the child phone next syncs."
        ) {
            Button {
                newPin = ""
                showPinChange = true
            } label: {
                ParentCardRow(
                    symbol: "key.fill",
                    title: "Change Child PIN",
                    showsChevron: false
                )
            }
            .buttonStyle(ParentPressableStyle())
            .tint(.primary)
        }
    }

    private func statusTint(_ status: ChildStatus) -> Color {
        if status.revoked == true { return ParentTheme.red }
        if status.paused == true { return ParentTheme.orange }
        return status.isHealthy ? ParentTheme.accent : Color.secondary
    }

    // MARK: - Sections

    /// The browser name that fits the child's phone.
    private var browserName: String {
        child?.platform == "android" ? "Chrome" : "Safari"
    }

    private func statusSection(_ child: ChildRecord) -> some View {
        let status = child.status
        let tint = statusTint(status)
        return ParentCardGroup(title: "Status") {
            HStack(alignment: .center) {
                ParentStatusBadge(text: status.stateText, tint: tint)
                Spacer(minLength: 0)
                Text(status.lastSeenText)
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
            }

            Divider()

            ParentStatusRow(
                symbol: "hand.raised.fill",
                title: "Blocked today",
                value: "\(status.blocked ?? 0)",
                isOn: nil
            )

            Divider()

            ParentStatusRow(
                symbol: "magnifyingglass",
                title: "Lookups today",
                value: "\(status.queries ?? 0)",
                isOn: nil
            )

            Divider()

            ParentStatusRow(
                symbol: "checkmark.seal",
                title: "Leak check",
                value: status.canaryText,
                isOn: status.canary == "filtered" ? true : (status.canary == "leaking" ? false : nil)
            )

            Divider()

            ParentStatusRow(
                symbol: "person.badge.key",
                title: "Parent PIN",
                value: status.pinSet == true ? "Set" : "Not set",
                isOn: status.pinSet == true ? true : false
            )

            Divider()

            ParentStatusRow(
                symbol: "iphone",
                title: "Device name",
                value: child.reportedDeviceName,
                isOn: nil
            )

            if let model = child.model, !model.isEmpty {
                Divider()

                ParentStatusRow(
                    symbol: "cpu",
                    title: "Device model",
                    value: model,
                    isOn: nil
                )
            }

            if let version = status.appVersion, !version.isEmpty {
                Divider()

                ParentStatusRow(
                    symbol: "info.circle",
                    title: "App version",
                    value: version,
                    isOn: nil
                )
            }

            if let linkedAt = child.linkedAt, linkedAt > 0 {
                Divider()

                ParentStatusRow(
                    symbol: "link",
                    title: "Linked",
                    value: dateText(linkedAt),
                    isOn: nil
                )
            }
        }
    }

    private func weeklyReportSection(_ child: ChildRecord) -> some View {
        let days = Array(child.reportList.reversed())
        return ParentCardGroup(
            title: "Weekly report",
            footer: "The last seven days from this child phone. Screen time shows when the phone reports it. The report fills in as the child phone syncs."
        ) {
            if days.isEmpty {
                Text("No activity report from this child phone yet.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(days) { day in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(day.dateText)
                                    .font(.system(.subheadline, weight: .bold))
                                    .foregroundStyle(ParentTheme.ink)
                                Spacer(minLength: 8)
                                if day.screenMinutes > 0 {
                                    ParentStatusBadge(text: "\(day.screenMinutes) min screen time", tint: ParentTheme.accent)
                                }
                            }
                            HStack(spacing: 18) {
                                reportMetric("Blocked", day.blocked)
                                reportMetric("Requests", day.requests)
                                reportMetric("Events", day.events)
                                if day.screenMinutes <= 0 {
                                    reportMetric("Checked", day.queries)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                        if day.id != days.last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private func reportMetric(_ label: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(value)")
                .font(.system(.subheadline, weight: .bold))
                .foregroundStyle(ParentTheme.ink)
                .monospacedDigit()
            Text(label)
                .font(.system(.caption2, weight: .semibold))
                .foregroundStyle(ParentTheme.body)
        }
    }

    private func requestsSection(_ child: ChildRecord) -> some View {
        let requests = child.requestList.sorted { left, right in
            if left.isOpen != right.isOpen { return left.isOpen }
            return left.at > right.at
        }
        return ParentCardGroup(
            title: "Request history",
            footer: "Open site requests come first with Allow and Deny buttons. Past allowed, denied and expired requests stay below as history. Allowing a site adds it to the allow list for the chosen time and applies when the child phone next syncs."
        ) {
            if requests.isEmpty {
                Text("No site requests from this child phone yet.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(requests) { request in
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            reviewRequest = request
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                ParentSymbolTile(symbol: "questionmark.bubble.fill", tint: request.isOpen ? ParentTheme.orange : (request.state == "allowed" ? ParentTheme.accent : ParentTheme.red))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(request.domain)
                                        .font(.system(.subheadline, weight: .bold))
                                        .foregroundStyle(ParentTheme.ink)
                                        .lineLimit(1)
                                    if let note = request.note, !note.isEmpty {
                                        Text(note)
                                            .font(.system(.footnote, weight: .semibold))
                                            .foregroundStyle(ParentTheme.body)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Text(request.isOpen ? request.timeText : request.stateText)
                                        .font(.system(.caption, weight: .semibold))
                                        .foregroundStyle(ParentTheme.body)
                                }
                                Spacer(minLength: 8)
                                if !request.isOpen {
                                    ParentStatusBadge(
                                        text: request.state == "expired" ? "Expired" : (request.state == "allowed" ? "Allowed" : "Denied"),
                                        tint: request.state == "expired" ? ParentTheme.body : (request.state == "allowed" ? ParentTheme.accent : ParentTheme.red)
                                    )
                                } else {
                                    Image(systemName: "chevron.right")
                                        .font(.system(.footnote, weight: .bold))
                                        .foregroundStyle(ParentTheme.body.opacity(0.6))
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if request.isOpen {
                            HStack(spacing: 10) {
                                Menu {
                                    Button("30 minutes") { answer(request, allow: true, minutes: 30) }
                                    Button("1 hour") { answer(request, allow: true, minutes: 60) }
                                    Button("1 day") { answer(request, allow: true, minutes: 24 * 60) }
                                    Button("1 week") { answer(request, allow: true, minutes: 7 * 24 * 60) }
                                    Button("Always") { answer(request, allow: true, minutes: nil) }
                                } label: {
                                    Text(answeringId == request.id ? "Saving…" : "Allow…")
                                        .font(.system(.subheadline, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 9)
                                        .background(ParentTheme.accent, in: Capsule())
                                }
                                .disabled(answeringId != nil)

                                Button {
                                    answer(request, allow: false, minutes: nil)
                                } label: {
                                    Text("Deny")
                                        .font(.system(.subheadline, weight: .bold))
                                        .foregroundStyle(ParentTheme.red)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 9)
                                        .background(ParentTheme.red.opacity(0.12), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .disabled(answeringId != nil)
                            }
                        }
                    }
                    .padding(.vertical, 2)

                    if request.id != requests.last?.id {
                        Divider()
                    }
                }
                }
            }
        }
    }

    /// Opens the allow or deny prompt when this page was opened from a site
    /// request notification.
    private func presentPendingRequest() {
        guard let id = ParentRoute.pendingRequestId else { return }
        guard let request = child?.requestList.first(where: { $0.id == id && $0.isOpen }) else { return }
        ParentRoute.pendingRequestId = nil
        promptRequest = request
    }

    private func answerPrompt(_ request: ChildRequest, allow: Bool, minutes: Double?) {
        promptRequest = nil
        answer(request, allow: allow, minutes: minutes)
    }

    private func answer(_ request: ChildRequest, allow: Bool, minutes: Double?) {
        guard answeringId == nil else { return }
        answeringId = request.id
        Task {
            _ = await model.answerRequest(
                childId: childId,
                requestId: request.id,
                allow: allow,
                minutes: minutes
            )
            answeringId = nil
        }
    }

    private func protectionSection(_ child: ChildRecord) -> some View {
        ParentCardGroup(
            title: "Filters & VPN",
            footer: "The filter VPN sends every app's lookups through Netlock. Turning it off stops filtering every app on the child phone."
        ) {
            ParentCardToggle(
                symbol: "shield.lefthalf.filled",
                title: "Filter all apps (VPN)",
                subtitle: draft.filterVpn ? "Every app is filtered" : "Filter VPN is off",
                isOn: Binding(
                    get: { draft.filterVpn },
                    set: { value in set { $0.filterVpn = value } }
                )
            )

            Divider()

            ParentCardToggle(
                symbol: "hand.raised.fill",
                title: "Adult content filter",
                isOn: Binding(
                    get: { draft.adultFilter },
                    set: { value in set { $0.adultFilter = value } }
                )
            )

            Divider()

            ParentCardToggle(
                symbol: "dice.fill",
                title: "Gambling filter",
                subtitle: "Blocks betting and casino sites",
                isOn: Binding(
                    get: { draft.gamblingFilter },
                    set: { value in set { $0.gamblingFilter = value } }
                )
            )

            if child.platform != "android" {
                Divider()

                ParentCardToggle(
                    symbol: "eye.slash.fill",
                    title: "Safari skin filter",
                    isOn: Binding(
                        get: { draft.skinMask },
                        set: { value in set { $0.skinMask = value } }
                    )
                )
            } else {
                Divider()

                ParentCardToggle(
                    symbol: "magnifyingglass.circle",
                    title: "Safe search",
                    subtitle: "Forces safe results in search engines",
                    isOn: Binding(
                        get: { draft.safeSearch },
                        set: { value in set { $0.safeSearch = value } }
                    )
                )
            }
        }
    }

    private func subHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(.subheadline, weight: .bold))
            .foregroundStyle(ParentTheme.ink)
    }

    private func blockingSection(_ child: ChildRecord) -> some View {
        ParentCardGroup(
            title: "Blocking",
            footer: "Custom rules. Blocks these apps, sites and words in every app. Allowed sites win over the blocklist and keywords."
        ) {
            subHeader("Blocked apps")
            blockedAppsContent
            Divider()
            subHeader("App categories")
            appCategoriesContent(child)
            Divider()
            subHeader("Blocked sites")
            blockedSitesContent
            Divider()
            Group {
                subHeader("Allowed sites")
                allowedSitesContent
                Divider()
                subHeader("Blocked words")
                keywordsContent
            }
        }
    }

    private func timeLimitsSection(_ child: ChildRecord) -> some View {
        ParentCardGroup(
            title: "Time limits",
            footer: "The daily limit stops all apps after the chosen minutes. App limits block each chosen app or website after its daily minutes. Pausing lifts app limits, quiet hours and the schedule until you turn it off."
        ) {
            dailyLimitContent
            Divider()
            subHeader("App limits")
            appLimitsContent(child)
            Divider()
            Button {
                showResetLimits = true
            } label: {
                ParentCardRow(
                    symbol: "arrow.counterclockwise",
                    tint: ParentTheme.red,
                    title: "Turn off all limits",
                    valueTint: ParentTheme.red,
                    showsChevron: false
                )
            }
            .buttonStyle(ParentPressableStyle())
            .tint(ParentTheme.red)
            .accessibilityHint("Asks you to confirm, then clears the daily limit, app limits, schedule and Quiet hours")
        }
        .animation(.smooth(duration: 0.25), value: draft.dailyLimit)
    }

    private func schedulesSection(_ child: ChildRecord) -> some View {
        ParentCardGroup(
            title: "Schedules",
            footer: "App schedule blocks the chosen apps in its window. Quiet hours shields every app except Netlock, Phone, FaceTime and Messages in its window."
        ) {
            scheduleContent(child)
            Divider()
            quietHoursContent
        }
        .animation(.smooth(duration: 0.25), value: draft.scheduleOn)
        .animation(.smooth(duration: 0.25), value: draft.quietOn)
    }

    @ViewBuilder
    private var keywordsContent: some View {
        Group {
            if draft.keywords.isEmpty {
                Text("No blocked words yet. Add a word below to block it in site names and searches.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(draft.keywords, id: \.self) { word in
                        HStack(spacing: 12) {
                            ParentSymbolTile(symbol: "textformat.abc", tint: .secondary)
                            Text(word)
                                .font(.system(.subheadline, weight: .semibold))
                                .foregroundStyle(ParentTheme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Button {
                                set { $0.keywords.removeAll { $0 == word } }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.body)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(word)")
                        }
                        .padding(.vertical, 2)

                        Divider()
                    }
                }
            }

            HStack(spacing: 12) {
                ParentSymbolTile(symbol: "plus", tint: .secondary)
                TextField("Add a word", text: $newKeyword)
                    .font(.system(.subheadline, weight: .semibold))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(addKeyword)
                Button("Add", action: addKeyword)
                    .buttonStyle(.borderless)
                    .fontWeight(.semibold)
                    .disabled(newKeyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    @ViewBuilder
    private func appLimitsContent(_ child: ChildRecord) -> some View {
        let apps = child.installedAppList
        let limited = Set(draft.appLimits.map(\.id))
        let available = apps.filter { !limited.contains($0.id) }
        Group {
            if draft.appLimits.isEmpty {
                Text("No app limits yet. Add one below to give an app or website a daily limit.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(draft.appLimits) { limit in
                        HStack(spacing: 12) {
                            AppIconView(id: limit.id, tint: .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(appName(limit.id, in: child))
                                    .font(.system(.subheadline, weight: .semibold))
                                    .foregroundStyle(ParentTheme.ink)
                                    .lineLimit(1)
                                Text("\(limit.minutes) min a day")
                                    .font(.system(.caption, weight: .semibold))
                                    .foregroundStyle(ParentTheme.body)
                            }
                            Spacer(minLength: 8)
                            Button {
                                set { settings in
                                    guard let index = settings.appLimits.firstIndex(where: { $0.id == limit.id }) else { return }
                                    settings.appLimits[index].minutes = min(max(settings.appLimits[index].minutes - 15, 15), 720)
                                }
                            } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Fewer minutes")
                            Button {
                                set { settings in
                                    guard let index = settings.appLimits.firstIndex(where: { $0.id == limit.id }) else { return }
                                    settings.appLimits[index].minutes = min(max(settings.appLimits[index].minutes + 15, 15), 720)
                                }
                            } label: {
                                Image(systemName: "plus.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("More minutes")
                            Button {
                                set { $0.appLimits.removeAll { $0.id == limit.id } }
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove limit")
                        }
                        .padding(.vertical, 2)

                        Divider()
                    }
                }
            }

            if available.isEmpty {
                Text(apps.isEmpty ? "The child phone has not shared its app list yet." : "All shared apps already have a limit.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
            } else {
                Button {
                    showLimitPicker.toggle()
                    if !showLimitPicker { limitQuery = "" }
                } label: {
                    ParentCardRow(
                        symbol: showLimitPicker ? "minus.circle.fill" : "plus.circle.fill",
                        title: showLimitPicker ? "Close the app list" : "Add an app limit",
                        value: "\(available.count) apps",
                        showsChevron: false
                    )
                }
                .buttonStyle(ParentPressableStyle())
                .tint(.primary)
                .accessibilityHint(showLimitPicker ? "Hides the app list" : "Shows a searchable list of apps")

                if showLimitPicker {
                    appLimitPicker(child, available: available)
                }
            }
        }
        .task(id: available.prefix(100).map(\.id)) {
            await appMeta.loadAll(ids: Array(available.prefix(100).map(\.id)))
        }
    }

    /// Searchable list of the apps that do not have a limit yet.
    @ViewBuilder
    private func appLimitPicker(_ child: ChildRecord, available: [InstalledApp]) -> some View {
        let text = limitQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = text.isEmpty
            ? available
            : available.filter {
                appMeta.displayName(id: $0.id, reported: $0.name).localizedCaseInsensitiveContains(text)
            }
        Group {
            ParentSearchField(placeholder: "Search apps", text: $limitQuery)

            if matches.isEmpty {
                Text("No apps match “\(limitQuery)”.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(matches.prefix(40))) { app in
                        HStack(spacing: 12) {
                            AppIconView(id: app.id, tint: .secondary)
                            Text(appMeta.displayName(id: app.id, reported: app.name))
                                .font(.system(.subheadline, weight: .semibold))
                                .foregroundStyle(ParentTheme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Button {
                                set { $0.appLimits.append(ParentAppLimit(id: app.id, minutes: 60)) }
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(ParentTheme.accent)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Add a limit for \(appMeta.displayName(id: app.id, reported: app.name))")
                        }
                        .padding(.vertical, 2)
                        Divider()
                    }
                }
                if matches.count > 40 {
                    Text("\(matches.count - 40) more. Type to narrow the list.")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(ParentTheme.body)
                }
            }
        }
    }

    @ViewBuilder
    private func scheduleContent(_ child: ChildRecord) -> some View {
        let apps = child.installedAppList
        let chosen = Set(draft.scheduleApps)
        Group {
            ParentCardToggle(
                symbol: "calendar.badge.clock",
                title: "Block chosen apps on a schedule",
                isOn: Binding(
                    get: { draft.scheduleOn },
                    set: { value in set { $0.scheduleOn = value } }
                )
            )

            if draft.scheduleOn {
                Divider()

                DatePicker("Starts", selection: minuteBinding(\.scheduleStart), displayedComponents: .hourAndMinute)
                    .font(.system(.subheadline, weight: .semibold))

                Divider()

                DatePicker("Ends", selection: minuteBinding(\.scheduleEnd), displayedComponents: .hourAndMinute)
                    .font(.system(.subheadline, weight: .semibold))

                Divider()

                if apps.isEmpty {
                    Text("The child phone has not shared its app list yet.")
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(ParentTheme.body)
                } else {
                    Menu {
                        ForEach(apps.prefix(100)) { app in
                            Button {
                                set { settings in
                                    if settings.scheduleApps.contains(app.id) {
                                        settings.scheduleApps.removeAll { $0 == app.id }
                                    } else {
                                        settings.scheduleApps.append(app.id)
                                    }
                                }
                            } label: {
                                Label(
                                    appMeta.displayName(id: app.id, reported: app.name),
                                    systemImage: chosen.contains(app.id) ? "checkmark.circle.fill" : appMeta.symbol(for: app.id)
                                )
                            }
                        }
                    } label: {
                        ParentCardRow(
                            symbol: "app.badge.checkmark",
                            title: "Apps in the schedule",
                            value: appListText(Array(chosen), in: child),
                            showsChevron: false
                        )
                    }
                    .tint(.primary)
                }
            }

            Divider()
            extraSchedulesContent
        }
        .task(id: apps.prefix(100).map(\.id)) {
            await appMeta.loadAll(ids: Array(apps.prefix(100).map(\.id)))
        }
    }

    @ViewBuilder
    private var extraSchedulesContent: some View {
        subHeader("Extra schedules")
        Text("Extra windows block the same chosen apps as the first schedule. For example, use one window for school days and one for weekends.")
            .font(.system(.footnote, weight: .semibold))
            .foregroundStyle(ParentTheme.body)
            .fixedSize(horizontal: false, vertical: true)
        if draft.extraSchedules.isEmpty {
            Text("No extra schedules yet.")
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(ParentTheme.body)
        }
        ForEach(draft.extraSchedules) { item in
            VStack(alignment: .leading, spacing: 10) {
                ParentCardToggle(
                    symbol: "calendar.badge.clock",
                    title: item.label.isEmpty ? "Extra schedule" : item.label,
                    subtitle: "Uses the same apps as the first schedule",
                    isOn: extraOnBinding(item.id)
                )
                HStack(spacing: 12) {
                    ParentSymbolTile(symbol: "tag", tint: .secondary)
                    TextField("Schedule name", text: extraLabelBinding(item.id))
                        .font(.system(.subheadline, weight: .semibold))
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                    Button(role: .destructive) {
                        set { $0.extraSchedules.removeAll { $0.id == item.id } }
                    } label: {
                        Image(systemName: "trash")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(ParentTheme.red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(item.label)")
                }
                if item.on {
                    DatePicker("Starts", selection: extraMinuteBinding(item.id, \.start), displayedComponents: .hourAndMinute)
                        .font(.system(.subheadline, weight: .semibold))
                    DatePicker("Ends", selection: extraMinuteBinding(item.id, \.end), displayedComponents: .hourAndMinute)
                        .font(.system(.subheadline, weight: .semibold))
                }
            }
            .padding(.vertical, 4)
            Divider()
        }
        if draft.extraSchedules.count < 5 {
            Button {
                let id = String(UUID().uuidString.prefix(8)).lowercased()
                set { settings in
                    settings.extraSchedules.append(
                        ExtraSchedule(
                            id: id,
                            label: "Schedule \(settings.extraSchedules.count + 1)",
                            on: true,
                            start: 15 * 60,
                            end: 17 * 60
                        )
                    )
                }
            } label: {
                ParentCardRow(
                    symbol: "plus.circle.fill",
                    title: "Add Another Schedule",
                    showsChevron: false
                )
            }
            .buttonStyle(ParentPressableStyle())
            .tint(.primary)
        } else {
            Text("You can add up to 5 extra schedules.")
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(ParentTheme.body)
        }
    }

    private func extraOnBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { draft.extraSchedules.first { $0.id == id }?.on ?? false },
            set: { value in setExtraSchedule(id) { $0.on = value } }
        )
    }

    private func extraLabelBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { draft.extraSchedules.first { $0.id == id }?.label ?? "" },
            set: { value in setExtraSchedule(id) { $0.label = String(value.prefix(40)) } }
        )
    }

    private func extraMinuteBinding(_ id: String, _ keyPath: WritableKeyPath<ExtraSchedule, Int>) -> Binding<Date> {
        Binding(
            get: {
                let minutes = draft.extraSchedules.first { $0.id == id }?[keyPath: keyPath] ?? 0
                return dateFromMinutes(minutes)
            },
            set: { date in
                let minutes = minutesFromDate(date)
                setExtraSchedule(id) { $0[keyPath: keyPath] = minutes }
            }
        )
    }

    private func setExtraSchedule(_ id: String, _ change: (inout ExtraSchedule) -> Void) {
        set { settings in
            guard let index = settings.extraSchedules.firstIndex(where: { $0.id == id }) else { return }
            change(&settings.extraSchedules[index])
        }
    }

    private func appName(_ id: String, in child: ChildRecord) -> String {
        let reported = child.installedAppList.first { $0.id == id }?.name ?? AppMetadata.cleanedName(for: id)
        return appMeta.displayName(id: id, reported: reported)
    }

    /// Joined app names for a summary row, for example "TikTok, Safari +2".
    private func appListText(_ ids: [String], in child: ChildRecord) -> String {
        let names = ids.map { appName($0, in: child) }
        if names.isEmpty { return "None" }
        if names.count <= 2 { return names.joined(separator: ", ") }
        return names.prefix(2).joined(separator: ", ") + " +\(names.count - 2)"
    }

    private func addKeyword() {
        let word = newKeyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard word.count >= 3, word.count <= 30,
              word.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
        else {
            model.message = "Enter a word of 3 to 30 letters or numbers."
            return
        }
        guard !draft.keywords.contains(word) else {
            model.message = "That word is already on the list."
            return
        }
        guard draft.keywords.count < 50 else {
            model.message = "You can add up to 50 words."
            return
        }
        newKeyword = ""
        set { $0.keywords.append(word) }
    }

    @ViewBuilder
    private var quietHoursContent: some View {
        Group {
            ParentCardToggle(
                symbol: "moon.stars.fill",
                title: "Quiet hours",
                isOn: Binding(
                    get: { draft.quietOn },
                    set: { value in set { $0.quietOn = value } }
                )
            )

            if draft.quietOn {
                Divider()

                DatePicker(
                    "Starts",
                    selection: minuteBinding(\.quietStart),
                    displayedComponents: .hourAndMinute
                )
                .font(.system(.subheadline, weight: .semibold))

                Divider()

                DatePicker(
                    "Ends",
                    selection: minuteBinding(\.quietEnd),
                    displayedComponents: .hourAndMinute
                )
                .font(.system(.subheadline, weight: .semibold))
            }
        }
    }

    @ViewBuilder
    private var dailyLimitContent: some View {
        Group {
            ParentCardToggle(
                symbol: "hourglass",
                title: "Daily screen time limit",
                isOn: Binding(
                    get: { draft.dailyLimit > 0 },
                    set: { value in
                        set { $0.dailyLimit = value ? 120 : 0 }
                    }
                )
            )

            if draft.dailyLimit > 0 {
                Divider()

                HStack(spacing: 12) {
                    ParentSymbolTile(symbol: "hourglass", tint: .secondary)
                    Text("Minutes a day")
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(ParentTheme.ink)
                    Spacer(minLength: 8)
                    Button {
                        set { $0.dailyLimit = min(max($0.dailyLimit - 15, 15), 12 * 60) }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Fewer minutes")

                    Text("\(draft.dailyLimit)")
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)
                        .monospacedDigit()
                        .frame(minWidth: 36)

                    Button {
                        set { $0.dailyLimit = min(max($0.dailyLimit + 15, 15), 12 * 60) }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("More minutes")
                }
            }

            Divider()

            ParentCardToggle(
                symbol: "pause.circle.fill",
                tint: draft.paused ? ParentTheme.orange : ParentTheme.accent,
                title: "Pause restrictions",
                subtitle: "Lifts app limits and quiet hours until turned off",
                isOn: Binding(
                    get: { draft.paused },
                    set: { value in set { $0.paused = value } }
                )
            )
        }
    }

    private var deviceProtectionSection: some View {
        ParentCardGroup(
            title: "Phone locks",
            footer: "These locks work with Screen Time. Changes apply when the child phone next syncs."
        ) {
            ParentCardToggle(
                symbol: "phone.arrow.up.right",
                title: "Keep Phone and Messages usable",
                subtitle: "During quiet hours and lockdown",
                isOn: Binding(
                    get: { draft.keepEssentials },
                    set: { value in set { $0.keepEssentials = value } }
                )
            )

            Divider()

            ParentCardToggle(
                symbol: "arrow.triangle.branch",
                title: "Allow other VPNs",
                subtitle: "Lets another VPN run for 1 hour",
                isOn: Binding(
                    get: { draft.allowOtherVPN },
                    set: { value in set { $0.allowOtherVPN = value } }
                )
            )

            Divider()

            ParentCardToggle(
                symbol: "trash.slash",
                title: "Prevent Netlock from being deleted",
                isOn: Binding(
                    get: { draft.denyRemoval },
                    set: { value in set { $0.denyRemoval = value } }
                )
            )

            Divider()

            ParentCardToggle(
                symbol: "arrow.down.app",
                title: "Block new app installs",
                isOn: Binding(
                    get: { draft.denyInstalls },
                    set: { value in set { $0.denyInstalls = value } }
                )
            )

            Divider()

            ParentCardToggle(
                symbol: "lock.slash.fill",
                                    title: "Only parent changes settings",
                    subtitle: "Child phone shows only a read-only protection summary",
                isOn: Binding(
                    get: { draft.parentOnly },
                    set: { value in set { $0.parentOnly = value } }
                )
            )
        }
    }

    @ViewBuilder
    private var blockedAppsContent: some View {
        let count = draft.blockedApps.count
        Group {
            ParentCardToggle(
                symbol: "lock.fill",
                title: "Block chosen apps",
                subtitle: count == 0
                    ? "Choose an app below first"
                    : "On for \(count) app\(count == 1 ? "" : "s")",
                isOn: Binding(
                    get: { !draft.blockedApps.isEmpty },
                    set: { value in
                        if value {
                            if draft.blockedApps.isEmpty {
                                model.message = "Choose an app to block first."
                            }
                        } else {
                            set { $0.blockedApps = [] }
                        }
                    }
                )
            )

            Divider()

            NavigationLink {
                BlockedAppsView(childId: childId, draft: $draft, onSet: { set($0) })
            } label: {
                ParentCardRow(
                    symbol: "app.badge.fill",
                    tint: count == 0 ? .secondary : ParentTheme.red,
                    title: "Choose apps to block",
                    value: count == 0 ? "None" : "\(count) blocked",
                    valueTint: count == 0 ? ParentTheme.body : ParentTheme.red
                )
            }
            .buttonStyle(ParentPressableStyle())
            .tint(.primary)
        }
    }

    @ViewBuilder
    private var blockedSitesContent: some View {
        Group {
            if draft.sites.isEmpty {
                Text("No blocked sites yet. Add a site below.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(draft.sites, id: \.self) { site in
                        HStack(spacing: 12) {
                            ParentSymbolTile(symbol: "globe", tint: .secondary)
                            Text(site)
                                .font(.system(.subheadline, weight: .semibold))
                                .foregroundStyle(ParentTheme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Button {
                                set { $0.sites.removeAll { $0 == site } }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.body)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(site)")
                        }
                        .padding(.vertical, 2)

                        Divider()
                    }
                }
            }

            HStack(spacing: 12) {
                ParentSymbolTile(symbol: "plus", tint: .secondary)
                TextField("Add a site, like example.com", text: $newSite)
                    .font(.system(.subheadline, weight: .semibold))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .onSubmit(addSite)
                Button("Add", action: addSite)
                    .buttonStyle(.borderless)
                    .fontWeight(.semibold)
                    .disabled(newSite.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    @ViewBuilder
    private var allowedSitesContent: some View {
        Group {
            if draft.allow.isEmpty {
                Text("No allowed sites yet. An allowed site always opens, even when it is blocked or holds a blocked word.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(draft.allow) { site in
                        HStack(spacing: 12) {
                            ParentSymbolTile(symbol: "checkmark.shield", tint: ParentTheme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(site.domain)
                                    .font(.system(.subheadline, weight: .semibold))
                                    .foregroundStyle(ParentTheme.ink)
                                    .lineLimit(1)
                                Text(site.expiryText)
                                    .font(.system(.caption, weight: .semibold))
                                    .foregroundStyle(ParentTheme.body)
                            }
                            Spacer(minLength: 8)
                            Button {
                                set { $0.allow.removeAll { $0.domain == site.domain } }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.body)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(site.domain)")
                        }
                        .padding(.vertical, 2)

                        Divider()
                    }
                }
            }

            HStack(spacing: 12) {
                ParentSymbolTile(symbol: "plus", tint: .secondary)
                TextField("Add a site, like example.com", text: $newAllow)
                    .font(.system(.subheadline, weight: .semibold))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .onSubmit(addAllow)
            }

            Divider()

            Picker("Allow for", selection: $allowDuration) {
                ForEach(AllowDuration.allCases) { duration in
                    Text(duration.label).tag(duration)
                }
            }
            .font(.system(.subheadline, weight: .semibold))

            Button {
                addAllow()
            } label: {
                Text("Allow Site")
            }
            .buttonStyle(ParentGlassButtonStyle(prominent: false))
            .disabled(newAllow.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    @ViewBuilder
    private func appCategoriesContent(_ child: ChildRecord) -> some View {
        let apps = child.installedAppList
        Text("Block a whole group at once. This adds every matching app on the child phone to the blocked list above. You can still unblock one app in the choose-apps screen.")
            .font(.system(.footnote, weight: .semibold))
            .foregroundStyle(ParentTheme.body)
            .fixedSize(horizontal: false, vertical: true)
        ForEach(ParentAppCategory.allCases) { category in
            let matching = apps.filter { ParentAppCategorizer.category(for: $0) == category }
            let newCount = matching.filter { !draft.blockedApps.contains($0.id) }.count
            Button {
                blockCategory(category, matching: matching)
            } label: {
                ParentCardRow(
                    symbol: category.symbol,
                    title: category.actionTitle,
                    value: matching.isEmpty ? "No apps" : (newCount == 0 ? "All blocked" : "\(newCount) apps"),
                    valueTint: newCount == 0 ? ParentTheme.body : ParentTheme.red,
                    showsChevron: false
                )
            }
            .buttonStyle(ParentPressableStyle())
            .tint(.primary)
            .disabled(newCount == 0)
            if category != ParentAppCategory.allCases.last {
                Divider()
            }
        }
    }

    private func blockCategory(_ category: ParentAppCategory, matching: [InstalledApp]) {
        if matching.isEmpty {
            model.message = "No matching \(category.title.lowercased()) were found on the child phone."
            return
        }
        let newIds = matching.map(\.id).filter { !draft.blockedApps.contains($0) }
        guard !newIds.isEmpty else {
            model.message = "All matching \(category.title.lowercased()) are already blocked."
            return
        }
        guard draft.blockedApps.count + newIds.count <= 100 else {
            model.message = "You can block up to 100 apps."
            return
        }
        set { $0.blockedApps.append(contentsOf: newIds) }
    }

    private func backupSection(_ child: ChildRecord) -> some View {
        let backups = child.backupList
        return ParentCardGroup(
            title: "Settings backup",
            footer: "Save up to 5 copies of this child's settings. Restoring replaces the current settings when the child phone next syncs."
        ) {
            Button {
                backupName = "Backup \(backups.count + 1)"
                showSaveBackup = true
            } label: {
                ParentCardRow(
                    symbol: "square.and.arrow.down",
                    title: "Save Current Settings",
                    showsChevron: false
                )
            }
            .buttonStyle(ParentPressableStyle())
            .tint(.primary)
            Divider()
            if backups.isEmpty {
                Text("No backups saved yet.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(backups) { backup in
                        HStack(spacing: 12) {
                            ParentSymbolTile(symbol: "clock.arrow.circlepath", tint: .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(backup.name)
                                    .font(.system(.subheadline, weight: .bold))
                                    .foregroundStyle(ParentTheme.ink)
                                    .lineLimit(1)
                                Text(backup.dateText)
                                    .font(.system(.caption, weight: .semibold))
                                    .foregroundStyle(ParentTheme.body)
                            }
                            Spacer(minLength: 8)
                            Button("Restore") {
                                confirmRestoreBackup = backup
                            }
                            .buttonStyle(.borderless)
                            .font(.system(.footnote, weight: .bold))
                            .tint(ParentTheme.accent)
                        }
                        .padding(.vertical, 2)
                        if backup.id != backups.last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private func activitySection(_ child: ChildRecord) -> some View {
        let all = Array(child.eventList.prefix(10))
        let text = activityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let events = text.isEmpty
            ? all
            : all.filter { $0.detail.localizedCaseInsensitiveContains(text) }
        return ParentCardGroup(
            title: "Child activity",
            footer: "Newest first. A notification is sent when a new event arrives."
        ) {
            if all.isEmpty {
                Text("No activity reported by this child phone yet.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                if all.count > 3 {
                    ParentSearchField(placeholder: "Search activity", text: $activityQuery)
                }

                if events.isEmpty {
                    Text("No activity matches “\(activityQuery)”.")
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(ParentTheme.body)
                } else {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(events) { event in
                            HStack(alignment: .top, spacing: 12) {
                                ParentSymbolTile(symbol: event.symbol, tint: eventTint(event))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(event.detail)
                                        .font(.system(.subheadline, weight: .semibold))
                                        .foregroundStyle(ParentTheme.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(event.timeText)
                                        .font(.system(.caption2, weight: .semibold))
                                        .foregroundStyle(ParentTheme.body)
                                }
                                Spacer(minLength: 8)
                                if event.kind == "unlink" {
                                    Button("Unlink") {
                                        showUnlink = true
                                    }
                                    .buttonStyle(.borderless)
                                    .font(.system(.footnote, weight: .bold))
                                    .tint(ParentTheme.red)
                                } else if event.kind == "request", model.isAccepted(event.id) {
                                    ParentStatusBadge(text: "Reviewed", tint: ParentTheme.accent)
                                }
                            }
                            .padding(.vertical, 2)

                            if event.id != events.last?.id {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
    }

    private func eventTint(_ event: ChildEvent) -> Color {
        switch event.kind {
        case "tamper": return ParentTheme.red
        case "pin", "request", "unlink": return ParentTheme.orange
        default: return ParentTheme.accent
        }
    }

    private func thisChildSection(_ child: ChildRecord) -> some View {
        ParentCardGroup(
            title: "This child",
            footer: "Unlinking removes the child from this parent phone and stops sync. The child phone keeps filtering."
        ) {
            CardField(
                symbol: "pencil",
                placeholder: "Name",
                text: $nameDraft,
                capitalization: .words
            )

            Button {
                Task { _ = await model.rename(childId: childId, name: nameDraft) }
            } label: {
                Text("Save Name")
            }
            .buttonStyle(ParentGlassButtonStyle(prominent: false))
            .disabled(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || nameDraft == child.name)

            Divider()

            Button(role: .destructive) {
                showUnlink = true
            } label: {
                ParentCardRow(
                    symbol: "iphone.slash",
                    tint: ParentTheme.red,
                    title: "Unlink This Child",
                    valueTint: ParentTheme.red,
                    showsChevron: false
                )
            }
            .buttonStyle(ParentPressableStyle())
            .tint(ParentTheme.red)
        }
    }

    // MARK: - Saving

    private func set(_ change: (inout ChildSettings) -> Void) {
        var updated = draft
        change(&updated)
        set(updated)
    }

    private func set(_ updated: ChildSettings) {
        guard updated != draft else { return }
        draft = updated
        pendingSaves += 1
        Task {
            let saved = await model.updateSettings(childId: childId, settings: updated)
            pendingSaves -= 1
            if pendingSaves == 0 {
                if let saved {
                    draft = saved
                } else if let current = child?.settings {
                    // A 409 replaced the local settings with the server copy.
                    draft = current
                }
            }
        }
    }

    private func addSite() {
        guard let domain = Self.normaliseDomain(newSite) else {
            model.message = "Enter a site name like example.com."
            return
        }
        guard !draft.sites.contains(domain) else {
            model.message = "That site is already on the blocked list."
            return
        }
        guard draft.sites.count < 50 else {
            model.message = "You can block up to 50 sites."
            return
        }
        newSite = ""
        set { $0.sites.append(domain) }
    }

    private func addAllow() {
        guard let domain = Self.normaliseDomain(newAllow) else {
            model.message = "Enter a site name like example.com."
            return
        }
        let until = allowDuration.seconds.map { (Date().timeIntervalSince1970 + $0) * 1000 }
        guard draft.allow.count < 50 || draft.allow.contains(where: { $0.domain == domain }) else {
            model.message = "You can allow up to 50 sites."
            return
        }
        newAllow = ""
        set { settings in
            settings.allow.removeAll { $0.domain == domain }
            settings.allow.append(ParentAllowedSite(domain: domain, until: until))
        }
    }

    // MARK: - Helpers

    private static func normaliseDomain(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://"] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
        }
        if let slash = name.firstIndex(of: "/") { name = String(name[..<slash]) }
        if name.hasSuffix(".") { name.removeLast() }
        guard name.contains("."), !name.contains(" "), name.count <= 253 else { return nil }
        guard name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }),
              !name.contains("..")
        else { return nil }
        return name
    }

    private func minuteBinding(_ keyPath: WritableKeyPath<ChildSettings, Int>) -> Binding<Date> {
        Binding(
            get: { dateFromMinutes(draft[keyPath: keyPath]) },
            set: { newDate in
                let minutes = minutesFromDate(newDate)
                set { $0[keyPath: keyPath] = minutes }
            }
        )
    }

    private func dateFromMinutes(_ minutes: Int) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: .now)
        return calendar.date(byAdding: .minute, value: minutes, to: start) ?? start
    }

    private func minutesFromDate(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private func dateText(_ milliseconds: Double) -> String {
        Date(timeIntervalSince1970: milliseconds / 1000)
            .formatted(date: .abbreviated, time: .shortened)
    }
}

// MARK: - Change request screen

/// A change request the child phone sent (for example a PIN-gated setting it
/// asked a parent to change). The parent accepts or declines it here.
struct ChangeRequestReviewView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let childId: String
    let eventId: String

    @State private var busy = false
    @State private var result: String?
    @State private var errorText: String?

    private var child: ChildRecord? { model.child(childId) }
    private var event: ChildEvent? { child?.eventList.first(where: { $0.id == eventId }) }

    private var decisionText: String? {
        if let result { return result }
        switch event?.decision {
        case "allowed": return "Accepted"
        case "denied": return "Declined"
        default: return nil
        }
    }

    /// True when Accept can apply a setting change for this request.
    private var hasChange: Bool {
        guard let event else { return false }
        return ParentModel.hasRequestedChange(event)
    }

    /// Exact change line, for example "Adult content filter: On → Off".
    private var changeLine: String? {
        guard let event, let change = event.change else { return nil }
        let label = ParentModel.changeLabel(change.key)
        let newText = ParentModel.newValueText(change)
        if let child, let old = ParentModel.currentValueText(key: change.key, settings: child.settings) {
            return "\(label): \(old) → \(newText)"
        }
        return "\(label): \(newText)"
    }

    var body: some View {
        NavigationStack {
            ParentScreenScaffold(
                symbol: "questionmark.bubble.fill",
                title: "Request",
                subtitle: child?.name ?? "Child phone",
                tint: ParentTheme.orange,
                isRefreshing: busy,
                onRefresh: { Task { await model.refresh(silent: true) } }
            ) {
                if let event {
                    ParentCard {
                        HStack(spacing: 12) {
                            ParentSymbolTile(symbol: event.symbol, tint: ParentTheme.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Change request")
                                    .font(.system(.title3, weight: .bold))
                                    .foregroundStyle(ParentTheme.ink)
                                Text(event.timeText)
                                    .font(.system(.caption, weight: .semibold))
                                    .foregroundStyle(ParentTheme.body)
                            }
                        }
                        if let changeLine {
                            Text(changeLine)
                                .font(.system(.callout, weight: .bold))
                                .foregroundStyle(ParentTheme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 4)
                        }
                        Text(event.detail)
                            .font(.system(.subheadline, weight: .semibold))
                            .foregroundStyle(ParentTheme.body)
                            .fixedSize(horizontal: false, vertical: true)
                        if changeLine == nil {
                            Text("The child asked to change: \(event.detail)")
                                .font(.system(.footnote, weight: .semibold))
                                .foregroundStyle(ParentTheme.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if let decisionText {
                        ParentCard {
                            ParentStatusBadge(
                                text: decisionText,
                                tint: decisionText == "Declined" || decisionText == "Request declined" ? ParentTheme.red : ParentTheme.accent
                            )
                            if decisionText == "Accepted" || decisionText == "Request accepted" {
                                Text("Waiting for the child phone to sync the change.")
                                    .font(.system(.footnote, weight: .semibold))
                                    .foregroundStyle(ParentTheme.body)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Button {
                                dismiss()
                            } label: {
                                Text("Done")
                            }
                            .buttonStyle(ParentGlassButtonStyle())
                        }
                    } else if hasChange {
                        ParentCardGroup(
                            title: "Your answer",
                            footer: "Accepting applies the change the child asked for. Declining keeps the current settings."
                        ) {
                            Button {
                                answer(allow: true)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark.circle.fill")
                                    Text("Accept")
                                    Spacer(minLength: 0)
                                }
                            }
                            .buttonStyle(ParentGlassButtonStyle(prominent: false))
                            .disabled(busy)

                            Divider()

                            Button {
                                answer(allow: false)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "xmark.circle.fill")
                                    Text("Decline")
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(ParentTheme.red)
                            }
                            .buttonStyle(ParentGlassButtonStyle(prominent: false))
                            .disabled(busy)
                        }
                    } else {
                        ParentCardGroup(
                            title: "Your answer",
                            footer: "This request has no setting to apply. Open the child page to change settings, or decline it."
                        ) {
                            ParentNoticeCard(
                                symbol: "info.circle.fill",
                                tint: ParentTheme.orange,
                                title: "No setting to apply",
                                message: "This request has no setting to apply. Open the child page to change settings."
                            )
                            Button {
                                openChildPage()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "slider.horizontal.3")
                                    Text("Open child page")
                                    Spacer(minLength: 0)
                                }
                            }
                            .buttonStyle(ParentGlassButtonStyle(prominent: false))

                            Divider()

                            Button {
                                answer(allow: false)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "xmark.circle.fill")
                                    Text("Decline")
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(ParentTheme.red)
                            }
                            .buttonStyle(ParentGlassButtonStyle(prominent: false))
                            .disabled(busy)
                        }
                    }

                    if let text = errorText ?? model.message {
                        ParentCard {
                            Text(text)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(ParentTheme.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    ParentCard {
                        ParentNoticeCard(
                            symbol: "questionmark.bubble",
                            tint: ParentTheme.orange,
                            title: "Request not found",
                            message: "This request may already be answered or the child phone is no longer linked."
                        )
                        Button {
                            dismiss()
                        } label: {
                            Text("Close")
                        }
                        .buttonStyle(ParentGlassButtonStyle())
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                        .font(.system(.callout, weight: .semibold))
                }
            }
        }
        .task {
            await model.refresh(silent: true)
        }
    }

    private func answer(allow: Bool) {
        guard !busy else { return }
        busy = true
        errorText = nil
        Task {
            let ok = await model.answerEventRequest(childId: childId, eventId: eventId, allow: allow)
            busy = false
            if ok {
                result = allow ? "Request accepted" : "Request declined"
            } else if let message = model.message {
                errorText = message
                model.message = nil
            }
        }
    }

    /// Closes this screen and opens the child page behind it.
    private func openChildPage() {
        ParentRoute.pendingChildId = childId
        ParentRoute.pendingRequestId = nil
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            NotificationCenter.default.post(name: .parentOpenChild, object: nil)
        }
    }
}

// MARK: - Site request screen

/// A site request on its own screen. The parent picks an allow time or denies
/// it. The answer is sent to the server at once, and the child phone gets the
/// new allow list on its next sync or push.
struct RequestReviewView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let childId: String
    let requestId: String

    @State private var busy = false
    @State private var result: String?
    @State private var errorText: String?

    private var child: ChildRecord? { model.child(childId) }
    private var request: ChildRequest? { child?.requestList.first(where: { $0.id == requestId }) }

    private let choices: [(label: String, minutes: Double?)] = [
        ("Allow for 30 minutes", 30),
        ("Allow for 1 hour", 60),
        ("Allow for 1 day", 24 * 60),
        ("Allow for 1 week", 7 * 24 * 60),
        ("Allow always", nil),
    ]

    var body: some View {
        NavigationStack {
            ParentScreenScaffold(
                symbol: "questionmark.bubble.fill",
                title: "Site request",
                subtitle: child?.name ?? "Child phone",
                tint: ParentTheme.orange,
                isRefreshing: busy,
                onRefresh: { Task { await model.refresh(silent: true) } }
            ) {
                if let request {
                    ParentCard {
                        HStack(spacing: 12) {
                            ParentSymbolTile(symbol: "globe", tint: result == nil ? ParentTheme.orange : ParentTheme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(request.domain)
                                    .font(.system(.title3, weight: .bold))
                                    .foregroundStyle(ParentTheme.ink)
                                Text(request.timeText)
                                    .font(.system(.caption, weight: .semibold))
                                    .foregroundStyle(ParentTheme.body)
                            }
                        }
                        if let note = request.note, !note.isEmpty {
                            Text("\"\(note)\"")
                                .font(.system(.subheadline, weight: .semibold))
                                .foregroundStyle(ParentTheme.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if let result {
                        ParentCard {
                            ParentNoticeCard(
                                symbol: "checkmark.circle.fill",
                                tint: ParentTheme.accent,
                                title: result,
                                message: "The child phone gets the change on its next sync or push."
                            )
                            Button {
                                dismiss()
                            } label: {
                                Text("Done")
                            }
                            .buttonStyle(ParentGlassButtonStyle())
                        }
                    } else if request.isOpen {
                        ParentCardGroup(
                            title: "Your answer",
                            footer: "Allowing adds this site to the child's allow list for the time you pick. Denying keeps it blocked."
                        ) {
                            ForEach(choices, id: \.label) { choice in
                                Button {
                                    answer(request, allow: true, minutes: choice.minutes)
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "checkmark.circle.fill")
                                        Text(choice.label)
                                        Spacer(minLength: 0)
                                    }
                                }
                                .buttonStyle(ParentGlassButtonStyle(prominent: false))
                                .disabled(busy)
                            }

                            Divider()

                            Button {
                                answer(request, allow: false, minutes: nil)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "xmark.circle.fill")
                                    Text("Deny")
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(ParentTheme.red)
                            }
                            .buttonStyle(ParentGlassButtonStyle(prominent: false))
                            .disabled(busy)
                        }
                    } else {
                        ParentCard {
                            ParentStatusBadge(
                                text: request.stateText,
                                tint: request.state == "allowed" ? ParentTheme.accent : ParentTheme.red
                            )
                            Button {
                                dismiss()
                            } label: {
                                Text("Done")
                            }
                            .buttonStyle(ParentGlassButtonStyle())
                        }
                    }

                    if let text = errorText ?? model.message {
                        ParentCard {
                            Text(text)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(ParentTheme.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    ParentCard {
                        ParentNoticeCard(
                            symbol: "questionmark.bubble",
                            tint: ParentTheme.orange,
                            title: "Request not found",
                            message: "This request may already be answered or the child phone is no longer linked."
                        )
                        Button {
                            dismiss()
                        } label: {
                            Text("Close")
                        }
                        .buttonStyle(ParentGlassButtonStyle())
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                        .font(.system(.callout, weight: .semibold))
                }
            }
        }
        .task {
            await model.refresh(silent: true)
            if model.child(childId) == nil { errorText = nil }
        }
    }

    private func answer(_ request: ChildRequest, allow: Bool, minutes: Double?) {
        guard !busy else { return }
        busy = true
        errorText = nil
        Task {
            let ok = await model.answerRequest(childId: childId, requestId: request.id, allow: allow, minutes: minutes)
            busy = false
            if ok {
                result = allow ? "\(request.domain) is now allowed" : "\(request.domain) was denied"
            } else if let message = model.message {
                errorText = message
                model.message = nil
            }
        }
    }
}
