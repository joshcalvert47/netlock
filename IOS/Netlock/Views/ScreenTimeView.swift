import FamilyControls
import SwiftUI

struct ScreenTimeView: View {
    @Environment(ProtectionModel.self) private var model

    private enum PickerTarget: Int, Identifiable {
        case apps
        var id: Int { rawValue }

        var title: String { "Lock Apps" }

        var noun: String { "apps" }
    }

    @State private var pickerTarget: PickerTarget?
    @State private var pinRequest: PINRequest?
    @State private var showLimitPicker = false
    @State private var pendingLimitSelection: FamilyActivitySelection?
    @State private var showLimitMinutes = false
    @State private var limitMinutesText = "60"
    @State private var showSchedulePicker = false
    @State private var newDomain = ""
    @State private var newKeyword = ""
    @State private var siteSearch = ""
    @State private var keywordSearch = ""

    var body: some View {
        NavigationStack {
            ScreenScaffold(
                symbol: "hand.raised.fill",
                title: "Blockers",
                subtitle: headerSubtitle,
                spacing: 14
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

                        Divider()

                        Button {
                            Task { await model.authorize(as: .child) }
                        } label: {
                            CardRow(symbol: "person.2", title: "Set up for a child")
                        }
                        .buttonStyle(PressableStyle())
                        .tint(.primary)
                    }
                    .cardEntrance(index: 0)
                }

                CardGroup(
                    title: "Safari extensions",
                    footer: model.safariExtensionsOff
                        ? "Turn on both extensions in Safari. Set each one to Allow on All Websites."
                        : "Both extensions are on. In Safari settings, set each one to Allow on All Websites."
                ) {
                    SafariExtensionRows()

                    if model.safariExtensionsOff, model.isAuthorized {
                        Divider()

                        NoticeCard(
                            symbol: "lock.fill",
                            title: "Safari switch is off",
                            message: "Turn off Screen Time access, turn the extension on, then allow access again."
                        )
                    }
                }
                .cardEntrance(index: 1)

                CardGroup(
                    title: "Filters",
                    footer: "Adult content blocks adult sites. Skin filter covers skin in grey. Keywords are always on."
                ) {
                    CardToggle(
                        symbol: "hand.raised.fill",
                        title: "Adult content",
                        isOn: adultFilterBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    CardToggle(
                        symbol: "eye.slash.fill",
                        title: "Skin filter",
                        isOn: skinFilterBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    StatusRow(
                        symbol: "text.magnifyingglass",
                        title: "Keyword filter",
                        value: "On",
                        isOn: true
                    )
                }
                .cardEntrance(index: 2)

                CardGroup(
                    title: "Blocking",
                    footer: "Custom rules. Blocks these apps, sites and words in every app."
                ) {
                    blockedAppsBlock
                    blockedSitesBlock
                    blockedWordsBlock
                }
                .cardEntrance(index: 3)

                CardGroup(
                    title: "Time limits",
                    footer: "Apps and websites with a limit stop after their daily time and reset at midnight. Pausing turns off app limits, schedules and quiet hours for a set time."
                ) {
                    CardToggle(
                        symbol: "hourglass",
                        title: "Daily screen time limit",
                        subtitle: "Stops all apps after the chosen minutes",
                        isOn: dailyLimitBinding,
                        isEnabled: model.isAuthorized
                    )

                    if model.dailyLimitMinutes > 0 {
                        Divider()

                        HStack(spacing: 12) {
                            SymbolTile(symbol: "hourglass", tint: .secondary)
                            Text("Minutes a day")
                                .font(.subheadline.weight(.semibold))
                            Spacer(minLength: 8)
                            Button {
                                changeDailyLimit(by: -15)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Fewer minutes")

                            Text("\(model.dailyLimitMinutes)")
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .frame(minWidth: 36)

                            Button {
                                changeDailyLimit(by: 15)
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

                    Text("App limits")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .padding(.vertical, 2)

                    Button {
                        guard model.isAuthorized else { return }
                        showLimitPicker = true
                    } label: {
                        CardRow(
                            symbol: "plus.circle",
                            title: "Add apps or websites with a limit",
                            showsChevron: true
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)
                    .disabled(!model.isAuthorized)

                    if model.limitRules.isEmpty {
                        EmptyListLine(
                            symbol: "hourglass",
                            text: "No app or website limits yet. Add apps or websites to start a limit."
                        )
                    } else {
                        Divider()

                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(model.limitRules) { rule in
                                limitRuleRow(rule)

                                if rule.id != model.limitRules.last?.id {
                                    Divider()
                                }
                            }
                        }
                    }

                    Divider()

                    if model.restrictionsPaused {
                        StatusRow(
                            symbol: "pause.circle.fill",
                            title: "Restrictions paused",
                            value: pauseEndLabel,
                            isOn: false
                        )

                        Divider()

                        Button {
                            model.resumeRestrictions()
                        } label: {
                            CardRow(
                                symbol: "play.fill",
                                title: "Resume restrictions",
                                showsChevron: false
                            )
                        }
                        .buttonStyle(PressableStyle())
                        .tint(.primary)
                    } else {
                        pauseRow("15 minutes", duration: 15 * 60)

                        Divider()

                        pauseRow("30 minutes", duration: 30 * 60)

                        Divider()

                        pauseRow("1 hour", duration: 60 * 60)

                        Divider()

                        pauseRow("Until I resume", duration: nil)
                    }
                }
                .cardEntrance(index: 4)

                CardGroup(
                    title: "Schedules",
                    footer: "Blocks chosen apps at set times. Quiet hours blocks everything except Phone, FaceTime and Messages."
                ) {
                    Group {
                        CardToggle(
                            symbol: "calendar.badge.clock",
                            title: "Block apps on a schedule",
                            isOn: scheduleOnBinding,
                            isEnabled: model.isAuthorized
                        )

                        Divider()

                        DatePicker(
                            "Schedule starts",
                            selection: scheduleStartBinding,
                            displayedComponents: .hourAndMinute
                        )
                        .font(.subheadline.weight(.semibold))

                        DatePicker(
                            "Schedule ends",
                            selection: scheduleEndBinding,
                            displayedComponents: .hourAndMinute
                        )
                        .font(.subheadline.weight(.semibold))

                        Divider()

                        Button {
                            chooseScheduleApps()
                        } label: {
                            CardRow(
                                symbol: "square.grid.2x2",
                                title: "Apps blocked on schedule",
                                value: "\(scheduleAppsCount)",
                                showsChevron: true
                            )
                        }
                        .buttonStyle(PressableStyle())
                        .tint(.primary)
                        .disabled(!model.isAuthorized)

                        if scheduleAppsCount == 0 {
                            EmptyListLine(
                                symbol: "square.grid.2x2",
                                text: "No apps chosen yet. Pick apps in Apps blocked on schedule."
                            )
                        }
                    }

                    Divider()

                    CardToggle(
                        symbol: "moon.stars.fill",
                        title: "Quiet hours",
                        subtitle: "Blocks all apps except Phone, FaceTime and Messages",
                        isOn: bedtimeOnBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    DatePicker(
                        "Quiet hours start",
                        selection: bedtimeStartBinding,
                        displayedComponents: .hourAndMinute
                    )
                    .font(.subheadline.weight(.semibold))

                    DatePicker(
                        "Quiet hours end",
                        selection: bedtimeEndBinding,
                        displayedComponents: .hourAndMinute
                    )
                    .font(.subheadline.weight(.semibold))
                }
                .cardEntrance(index: 5)

                CardGroup(
                    title: "This app",
                    footer: "Protects Netlock and keeps Phone and Messages usable."
                ) {
                    CardToggle(
                        symbol: "trash.slash",
                        title: "Prevent Netlock from being deleted",
                        isOn: removalBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    CardToggle(
                        symbol: "arrow.down.app",
                        title: "Block new app installs",
                        isOn: installsBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    CardToggle(
                        symbol: "phone.arrow.up.right",
                        title: "Keep Phone and Messages usable",
                        isOn: Binding(
                            get: { model.keepEssentialsOn },
                            set: { model.setKeepEssentials($0) }
                        )
                    )
                }
                .cardEntrance(index: 6)
            }
            .refreshable { await model.reload() }
            .sheet(item: $pickerTarget) { target in
                AppPickerSheet(title: target.title, selection: model.appsPickerSelection) {
                    model.saveAppSelection($0)
                }
            }
            .sheet(isPresented: $showLimitPicker, onDismiss: {
                if pendingLimitSelection != nil {
                    limitMinutesText = "60"
                    showLimitMinutes = true
                }
            }) {
                AppPickerSheet(title: "Limit apps and websites", selection: FamilyActivitySelection()) { selection in
                    pendingLimitSelection = selection
                }
            }
            .sheet(isPresented: $showSchedulePicker) {
                AppPickerSheet(
                    title: "Schedule apps",
                    selection: model.limitScheduleSelection
                ) { selection in
                    model.setLimitScheduleSelection(selection)
                }
            }
            .alert("Daily limit", isPresented: $showLimitMinutes) {
                TextField("Minutes a day", text: $limitMinutesText)
                    .keyboardType(.numberPad)
                Button("Add") {
                    if let selection = pendingLimitSelection,
                       let minutes = Int(limitMinutesText), minutes >= 1 {
                        model.addLimitRule(selection: selection, minutes: minutes)
                    }
                    pendingLimitSelection = nil
                }
                Button("Cancel", role: .cancel) {
                    pendingLimitSelection = nil
                }
            } message: {
                Text("How many minutes a day can these apps and websites be used?")
            }
            .pinGate($pinRequest)
            .task { await model.refresh() }
        }
    }

    // MARK: - Blocking blocks

    /// Blocked apps: the picker row, the master switch and a short empty hint.
    @ViewBuilder
    private var blockedAppsBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Blocked apps")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.ink)
                .padding(.vertical, 2)

            Button {
                choose(.apps)
            } label: {
                CardRow(
                    symbol: "square.grid.2x2",
                    title: "Apps to lock",
                    value: "\(model.lockedAppsCount)",
                    showsChevron: true
                )
            }
            .buttonStyle(PressableStyle())
            .tint(.primary)
            .disabled(!model.isAuthorized)

            if model.lockedAppsCount == 0 {
                EmptyListLine(
                    symbol: "square.grid.2x2",
                    text: "No apps locked yet. Tap Apps to lock to choose apps."
                )
            }

            Divider()

            CardToggle(
                symbol: "lock.fill",
                title: "Block chosen apps",
                isOn: appsLockedBinding,
                isEnabled: model.isAuthorized
            )
        }
    }

    private var filteredDomains: [String] {
        let query = siteSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return model.blockedDomains }
        return model.blockedDomains.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    /// Blocked sites: a search field when the list has entries, then the add row.
    @ViewBuilder
    private var blockedSitesBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Blocked sites")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.ink)
                .padding(.vertical, 2)

            if model.blockedDomains.isEmpty {
                EmptyListLine(symbol: "globe", text: "No blocked sites yet. Add a site below.")
            } else {
                SearchField(placeholder: "Search blocked sites", text: $siteSearch)

                let matches = filteredDomains
                if matches.isEmpty {
                    EmptyListLine(symbol: "magnifyingglass", text: "No sites match your search.")
                } else {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(matches, id: \.self) { domain in
                            domainRow(domain)
                            if domain != matches.last {
                                Divider()
                            }
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                SymbolTile(symbol: "plus", tint: .secondary)
                TextField("Add a site", text: $newDomain)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .onSubmit(addDomain)
                Button("Add", action: addDomain)
                    .buttonStyle(.borderless)
                    .fontWeight(.semibold)
                    .disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func domainRow(_ domain: String) -> some View {
        HStack(spacing: 12) {
            SymbolTile(symbol: "globe", tint: .secondary)
            Text(domain)
                .font(.subheadline)
            Spacer(minLength: 8)
            Button {
                removeDomain(domain)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.body)
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(domain)")
        }
        .padding(.vertical, 2)
    }

    private var filteredKeywords: [String] {
        let query = keywordSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return model.userKeywords }
        return model.userKeywords.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    /// Blocked words: built-in count, custom words with search, then the add row.
    @ViewBuilder
    private var blockedWordsBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Blocked words")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.ink)
                .padding(.vertical, 2)

            HStack {
                Text("Built-in words")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text("\(NetlockShared.defaultKeywords.count) built in")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if model.userKeywords.isEmpty {
                EmptyListLine(
                    symbol: "text.magnifyingglass",
                    text: "No extra words yet. Built-in words are always on."
                )
            } else {
                SearchField(placeholder: "Search blocked words", text: $keywordSearch)

                let matches = filteredKeywords
                if matches.isEmpty {
                    EmptyListLine(symbol: "magnifyingglass", text: "No words match your search.")
                } else {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(matches, id: \.self) { keyword in
                            keywordRow(keyword)
                            if keyword != matches.last {
                                Divider()
                            }
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                SymbolTile(symbol: "plus", tint: .secondary)
                TextField("Add a word", text: $newKeyword)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(addKeyword)
                Button("Add", action: addKeyword)
                    .buttonStyle(.borderless)
                    .fontWeight(.semibold)
                    .disabled(newKeyword.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func keywordRow(_ keyword: String) -> some View {
        HStack(spacing: 12) {
            SymbolTile(symbol: "text.magnifyingglass", tint: .secondary)
            Text(keyword)
                .font(.subheadline)
            Spacer(minLength: 8)
            Button {
                removeKeyword(keyword)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.body)
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(keyword)")
        }
        .padding(.vertical, 2)
    }

    private var headerSubtitle: String {
        guard model.isAuthorized else {
            return "Screen Time access is off."
        }
        var groups = 0
        if model.appsShielded { groups += 1 }
        if !model.limitRules.isEmpty { groups += 1 }
        if model.limitScheduleOn { groups += 1 }
        if model.bedtimeOn { groups += 1 }
        if model.dailyLimitMinutes > 0 { groups += 1 }
        if groups == 0 { return "No app controls on" }
        return groups == 1 ? "1 app control on" : "\(groups) app controls on"
    }

    /// One daily time limit, with the blocked apps listed under its headline.
    @ViewBuilder
    private func limitRuleRow(_ rule: ProtectionModel.LimitRule) -> some View {
        let reached = NetlockShared.limitReachedIDs.contains(rule.id.uuidString)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                SymbolTile(symbol: "hourglass", tint: reached ? Theme.red : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(reached
                         ? "Limit reached for today"
                         : "Blocked after \(durationLabel(rule.minutes)) a day")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(reached ? Theme.red : .primary)
                    Text(rule.appCount == 1 ? "1 item" : "\(rule.appCount) items")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button {
                    gate("Enter your parent PIN to remove an app limit.") {
                        model.removeLimitRule(id: rule.id)
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove limit")
            }
            ruleApps(rule.selection)
        }
        .padding(.vertical, 2)
    }

    /// Shows the names and icons of the apps in a limit rule, up to three.
    @ViewBuilder
    private func ruleApps(_ selection: FamilyActivitySelection) -> some View {
        let apps = Array(selection.applicationTokens).prefix(3)
        let remaining = max(0, 3 - apps.count)
        let categories = Array(selection.categoryTokens).prefix(remaining)
        let total = selection.applicationTokens.count + selection.categoryTokens.count
        let extra = total - apps.count - categories.count

        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(apps), id: \.self) { token in
                Label(token)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            ForEach(Array(categories), id: \.self) { token in
                Label(token)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if extra > 0 {
                Text("+\(extra) more")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 44)
    }

    /// Turns a number of minutes into a short label, like "1 hour" or "45 min".
    private func durationLabel(_ minutes: Int) -> String {
        let hours = minutes / 60
        let mins = minutes % 60
        if hours == 0 { return "\(mins) min" }
        if mins == 0 { return hours == 1 ? "1 hour" : "\(hours) hours" }
        return "\(hours) h \(mins) min"
    }

    // MARK: - Actions

    private func choose(_ target: PickerTarget) {
        guard model.pinSet else {
            pickerTarget = target
            return
        }
        pinRequest = PINRequest(
            title: "Enter your parent PIN to change blocked \(target.noun)."
        ) {
            pickerTarget = target
        }
    }

    private func turnOff(ifNeeded isOff: Bool, title: String, action: @escaping () async -> Void) {
        guard isOff, model.pinSet else {
            Task { await action() }
            return
        }
        pinRequest = PINRequest(title: title) { await action() }
    }

    // MARK: - App limits and schedule

    private var scheduleAppsCount: Int {
        model.limitScheduleSelection.applicationTokens.count
            + model.limitScheduleSelection.categoryTokens.count
    }

    private func gate(_ title: String, action: @escaping () -> Void) {
        guard model.pinSet else {
            action()
            return
        }
        pinRequest = PINRequest(title: title) { action() }
    }

    private func addDomain() {
        guard !newDomain.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.addBlockedDomain(newDomain)
        newDomain = ""
    }

    private func addKeyword() {
        guard !newKeyword.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.addKeyword(newKeyword)
        newKeyword = ""
    }

    private func removeDomain(_ domain: String) {
        gate("Enter your parent PIN to remove a blocked site.") {
            model.removeBlockedDomain(domain)
        }
    }

    private func removeKeyword(_ keyword: String) {
        gate("Enter your parent PIN to remove a keyword.") {
            model.removeKeyword(keyword)
        }
    }

    private func chooseScheduleApps() {
        if model.limitScheduleOn, model.pinSet {
            pinRequest = PINRequest(
                title: "Enter your parent PIN to change the scheduled apps."
            ) {
                showSchedulePicker = true
            }
        } else {
            showSchedulePicker = true
        }
    }

    private func timeLabel(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    private func date(for minute: Int) -> Date {
        Calendar.current.date(
            bySettingHour: minute / 60,
            minute: minute % 60,
            second: 0,
            of: .now
        ) ?? .now
    }

    private func minute(from date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private var scheduleOnBinding: Binding<Bool> {
        Binding(
            get: { model.limitScheduleOn },
            set: { value in
                if value {
                    model.setLimitSchedule(on: true)
                } else {
                    gate("Enter your parent PIN to turn off the schedule.") {
                        model.setLimitSchedule(on: false)
                    }
                }
            }
        )
    }

    private var scheduleStartBinding: Binding<Date> {
        Binding(
            get: { date(for: model.limitScheduleStart) },
            set: { newDate in
                let next = minute(from: newDate)
                guard next != model.limitScheduleStart else { return }
                let apply = { model.setLimitSchedule(start: next, end: model.limitScheduleEnd) }
                if model.limitScheduleOn, model.pinSet {
                    pinRequest = PINRequest(
                        title: "Enter your parent PIN to change the schedule."
                    ) { apply() }
                } else {
                    apply()
                }
            }
        )
    }

    private var scheduleEndBinding: Binding<Date> {
        Binding(
            get: { date(for: model.limitScheduleEnd) },
            set: { newDate in
                let next = minute(from: newDate)
                guard next != model.limitScheduleEnd else { return }
                let apply = { model.setLimitSchedule(start: model.limitScheduleStart, end: next) }
                if model.limitScheduleOn, model.pinSet {
                    pinRequest = PINRequest(
                        title: "Enter your parent PIN to change the schedule."
                    ) { apply() }
                } else {
                    apply()
                }
            }
        )
    }

    // MARK: - Bedtime, daily limit and pause

    private var bedtimeOnBinding: Binding<Bool> {
        Binding(
            get: { model.bedtimeOn },
            set: { value in
                if value {
                    model.setBedtime(on: true)
                } else {
                    gate("Enter your parent PIN to turn off bedtime mode.") {
                        model.setBedtime(on: false)
                    }
                }
            }
        )
    }

    private var bedtimeStartBinding: Binding<Date> {
        Binding(
            get: { date(for: model.bedtimeStart) },
            set: { newDate in
                let next = minute(from: newDate)
                guard next != model.bedtimeStart else { return }
                let apply = { model.setBedtimeWindow(start: next, end: model.bedtimeEnd) }
                if model.bedtimeOn, model.pinSet {
                    pinRequest = PINRequest(
                        title: "Enter your parent PIN to change bedtime."
                    ) { apply() }
                } else {
                    apply()
                }
            }
        )
    }

    private var bedtimeEndBinding: Binding<Date> {
        Binding(
            get: { date(for: model.bedtimeEnd) },
            set: { newDate in
                let next = minute(from: newDate)
                guard next != model.bedtimeEnd else { return }
                let apply = { model.setBedtimeWindow(start: model.bedtimeStart, end: next) }
                if model.bedtimeOn, model.pinSet {
                    pinRequest = PINRequest(
                        title: "Enter your parent PIN to change bedtime."
                    ) { apply() }
                } else {
                    apply()
                }
            }
        )
    }

    private var dailyLimitBinding: Binding<Bool> {
        Binding(
            get: { model.dailyLimitMinutes > 0 },
            set: { value in
                if value {
                    if model.dailyLimitMinutes <= 0 {
                        model.setDailyLimit(minutes: 120)
                    }
                } else {
                    gate("Enter your parent PIN to turn off the daily limit.") {
                        model.setDailyLimit(minutes: nil)
                    }
                }
            }
        )
    }

    private func changeDailyLimit(by delta: Int) {
        let next = min(max(model.dailyLimitMinutes + delta, 15), 12 * 60)
        guard next != model.dailyLimitMinutes else { return }
        if model.pinSet {
            pinRequest = PINRequest(
                title: "Enter your parent PIN to change the daily limit."
            ) {
                model.setDailyLimit(minutes: next)
            }
        } else {
            model.setDailyLimit(minutes: next)
        }
    }

    private func pauseRow(_ title: String, duration: TimeInterval?) -> some View {
        Button {
            gate("Enter your parent PIN to pause restrictions.") {
                model.pauseRestrictions(for: duration)
            }
        } label: {
            CardRow(symbol: "pause.fill", title: title, showsChevron: false)
        }
        .buttonStyle(PressableStyle())
        .tint(.primary)
    }

    private var pauseEndLabel: String {
        guard let until = model.restrictionsPausedUntil else { return "Paused" }
        if until.timeIntervalSinceNow > 365 * 86_400 { return "Until you resume" }
        return "Until \(timeLabel(minute(from: until)))"
    }

    // MARK: - Bindings

    private var appsLockedBinding: Binding<Bool> {
        Binding(
            get: { model.appsShielded },
            set: { value in
                turnOff(
                    ifNeeded: !value,
                    title: "Enter your parent PIN to unlock apps."
                ) { await model.setAppsLocked(value) }
            }
        )
    }

    private var adultFilterBinding: Binding<Bool> {
        Binding(
            get: { model.adultFilterOn },
            set: { value in
                turnOff(
                    ifNeeded: !value,
                    title: "Enter your parent PIN to turn off adult content filtering."
                ) { await model.setAdultFilter(value) }
            }
        )
    }

    private var skinFilterBinding: Binding<Bool> {
        Binding(
            get: { model.skinFilterOn },
            set: { value in
                turnOff(
                    ifNeeded: !value,
                    title: "Enter your parent PIN to turn off the skin filter."
                ) {
                    model.setSkinFilter(value)
                }
            }
        )
    }

    private var installsBinding: Binding<Bool> {
        Binding(
            get: { model.appInstallsBlocked },
            set: { value in
                turnOff(
                    ifNeeded: !value,
                    title: "Enter your parent PIN to allow new app installs."
                ) { await model.setAppInstallsBlocked(value) }
            }
        )
    }

    private var removalBinding: Binding<Bool> {
        Binding(
            get: { model.appRemovalBlocked },
            set: { value in
                turnOff(
                    ifNeeded: !value,
                    title: "Enter your parent PIN to allow Netlock to be deleted."
                ) { await model.setAppRemovalBlocked(value) }
            }
        )
    }
}
