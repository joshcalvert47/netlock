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
    @State private var newEntry = ""
    @State private var listSearch = ""
    @State private var entryTab: EntryTab = .block

    /// Which list the sites card shows. One card, three lists, one field.
    private enum EntryTab: String, CaseIterable, Identifiable {
        case block = "Block"
        case allow = "Allow"
        case words = "Words"

        var id: String { rawValue }

        var placeholder: String {
            switch self {
            case .block: "Add a site to block"
            case .allow: "Add a site to allow"
            case .words: "Add a word to block"
            }
        }
    }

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

                if model.canAskForAppListAccess {
                    CardGroup(
                        title: "Share this phone's app list",
                        footer: "Your parent can only choose apps to block from this list. Allow app and usage data in the Screen Time prompt."
                    ) {
                        Button {
                            Task { await model.requestAppListAccess() }
                        } label: {
                            CardRow(symbol: "square.and.arrow.up", title: "Allow App List Sharing")
                        }
                        .buttonStyle(PressableStyle())
                        .tint(.primary)
                    }
                    .cardEntrance(index: 1)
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
                    title: "Content filters",
                    footer: "Adult content blocks adult sites. The gambling filter blocks betting and casino sites. The skin filter greys out skin in Safari images. Blocked sites and words are in Sites and words below."
                ) {
                    CardToggle(
                        symbol: "hand.raised.fill",
                        title: "Adult content",
                        subtitle: "Blocks adult sites in apps and Safari",
                        isOn: adultFilterBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    CardToggle(
                        symbol: "dice.fill",
                        title: "Gambling filter",
                        subtitle: "Blocks betting and casino sites",
                        isOn: gamblingFilterBinding
                    )

                    Divider()

                    CardToggle(
                        symbol: "eye.slash.fill",
                        title: "Skin filter",
                        subtitle: "Greys out skin in images in Safari",
                        isOn: skinFilterBinding,
                        isEnabled: model.isAuthorized
                    )
                }
                .cardEntrance(index: 2)

                CardGroup(title: "Blocked apps") {
                    blockedAppsBlock
                }
                .cardEntrance(index: 3)

                CardGroup(
                    title: "Sites and words",
                    footer: "A blocked site or word fails in every app. An allowed site wins over both, for one hour or until you remove it."
                ) {
                    sitesAndWordsBlock
                }
                .cardEntrance(index: 4)

                CardGroup(
                    title: "Time limits",
                    footer: "Limits reset at midnight. The whole-phone limit keeps Phone, FaceTime and Messages open."
                ) {
                    Text("Apps and websites")
                        .font(.system(.subheadline, weight: .bold))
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

                    Text("Whole phone")
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .padding(.vertical, 2)

                    CardToggle(
                        symbol: "hourglass",
                        title: "Daily screen time limit",
                        subtitle: "Stops all apps after the chosen minutes",
                        isOn: dailyLimitBinding,
                        isEnabled: model.isAuthorized
                    )

                    if model.dailyLimitMinutes > 0 {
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
                }
                .cardEntrance(index: 5)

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

                    if !model.extraSchedules.isEmpty {
                        Divider()
                        Text("Extra schedules from your parent use the same apps and add more blocked times.")
                            .font(.footnote)
                            .foregroundStyle(Theme.body)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(model.extraSchedules) { entry in
                            StatusRow(
                                symbol: "calendar.badge.clock",
                                title: entry.label,
                                value: "\(timeLabel(entry.start))–\(timeLabel(entry.end))",
                                isOn: entry.on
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
                .cardEntrance(index: 6)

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
                .cardEntrance(index: 7)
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
                subtitle: "Chosen apps cannot be opened",
                isOn: appsLockedBinding,
                isEnabled: model.isAuthorized
            )
        }
    }

    /// One card for every site and word rule: a segmented picker on top, one
    /// search field, the matching list, then one add field that follows the tab.
    @ViewBuilder
    private var sitesAndWordsBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("List", selection: $entryTab) {
                ForEach(EntryTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: entryTab) { _, _ in
                listSearch = ""
                newEntry = ""
            }

            switch entryTab {
            case .block:
                blockSiteList
            case .allow:
                allowSiteList
            case .words:
                wordList
            }

            addEntryRow

            if entryTab == .allow {
                Button("Add for 1 hour only") {
                    addEntryForHour()
                }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderless)
                .disabled(newEntry.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    @ViewBuilder
    private var blockSiteList: some View {
        if !model.blockedDomains.isEmpty {
            SearchField(placeholder: "Search blocked sites", text: $listSearch)
            let matches = filterList(model.blockedDomains)
            if matches.isEmpty {
                EmptyListLine(symbol: "magnifyingglass", text: "No sites match your search.")
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(matches, id: \.self) { domain in
                        entryRow(symbol: "globe", title: domain) {
                            removeBlockedDomain(domain)
                        }
                        if domain != matches.last { Divider() }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var allowSiteList: some View {
        if !model.allowedSites.isEmpty {
            SearchField(placeholder: "Search allowed sites", text: $listSearch)
            let matches = filterList(model.allowedSites.map(\.domain))
            if matches.isEmpty {
                EmptyListLine(symbol: "magnifyingglass", text: "No sites match your search.")
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(matches, id: \.self) { domain in
                        let site = model.allowedSites.first { $0.domain == domain }
                        entryRow(
                            symbol: "checkmark.circle",
                            title: domain,
                            detail: allowedDetail(site?.until)
                        ) {
                            removeAllowedSite(domain)
                        }
                        if domain != matches.last { Divider() }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var wordList: some View {
        HStack {
            Text("Built-in words")
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 8)
            Text("\(NetlockShared.defaultKeywords.count) always on")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }

        if !model.userKeywords.isEmpty {
            SearchField(placeholder: "Search blocked words", text: $listSearch)
            let matches = filterList(model.userKeywords)
            if matches.isEmpty {
                EmptyListLine(symbol: "magnifyingglass", text: "No words match your search.")
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(matches, id: \.self) { keyword in
                        entryRow(symbol: "text.magnifyingglass", title: keyword) {
                            removeKeyword(keyword)
                        }
                        if keyword != matches.last { Divider() }
                    }
                }
            }
        }
    }

    private var addEntryRow: some View {
        HStack(spacing: 12) {
            SymbolTile(symbol: "plus", tint: .secondary)
            TextField(entryTab.placeholder, text: $newEntry)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(entryTab == .words ? .default : .URL)
                .submitLabel(.done)
                .onSubmit(addEntry)
            Button("Add", action: addEntry)
                .buttonStyle(.borderless)
                .fontWeight(.semibold)
                .disabled(newEntry.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    /// One row shape for every entry, so the three lists read the same.
    private func entryRow(
        symbol: String,
        title: String,
        detail: String? = nil,
        onRemove: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            SymbolTile(symbol: symbol, tint: .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.body)
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(title)")
        }
        .padding(.vertical, 2)
    }

    private func filterList(_ items: [String]) -> [String] {
        let query = listSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    /// "Until 15:30 today" for a timed allow, or "Always on" for one with no end.
    private func allowedDetail(_ until: Date?) -> String {
        guard let until else { return "Until you remove it" }
        return "Until " + until.formatted(date: .omitted, time: .shortened)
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

    /// The add button follows the tab: a blocked site, an allowed site or a
    /// blocked word.
    private func addEntry() {
        let text = newEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        switch entryTab {
        case .block:
            model.addBlockedDomain(text)
        case .allow:
            model.addAllowedSite(text)
        case .words:
            model.addKeyword(text)
        }
        newEntry = ""
    }

    private func addEntryForHour() {
        let text = newEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.addAllowedSite(text, hours: 1)
        newEntry = ""
    }

    private func removeBlockedDomain(_ domain: String) {
        gate("Enter your parent PIN to remove a blocked site.") {
            model.removeBlockedDomain(domain)
        }
    }

    private func removeAllowedSite(_ domain: String) {
        gate("Enter your parent PIN to remove an allowed site.") {
            model.removeAllowedSite(domain)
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

    private var gamblingFilterBinding: Binding<Bool> {
        Binding(
            get: { model.gamblingFilterOn },
            set: { value in
                turnOff(
                    ifNeeded: !value,
                    title: "Enter your parent PIN to turn off the gambling filter."
                ) { await model.setGamblingFilter(value) }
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
