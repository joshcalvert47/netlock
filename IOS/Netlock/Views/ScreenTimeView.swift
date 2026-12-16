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

    var body: some View {
        NavigationStack {
            ScreenScaffold(
                symbol: "hand.raised.fill",
                title: "Blockers",
                subtitle: model.isAuthorized
                                            ? "\(controlsOn) of 2 controls on"
                    : "Access is off, so none of these controls can run."
            ) {
                if !model.isAuthorized {
                    CardGroup(
                        title: "Access",
                        footer: "Required for filtering, app locks, browsers and DNS."
                    ) {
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
                }

                CardGroup(
                    title: "Safari blocker",
                    footer: "Rules are bundled with the app and updated with each release. Browsers without this extension are filtered by the adult filter and the VPN."
                ) {
                    CardToggle(
                        symbol: "hand.raised.fill",
                        title: "Adult content",
                        subtitle: "Safari and in-app browsers",
                        isOn: adultFilterBinding,
                        isEnabled: model.isAuthorized
                    )

                    if SystemSettings.canOpenSafariExtensions {
                        Divider()

                        Button {
                            SystemSettings.openSafariExtensions()
                        } label: {
                            CardRow(symbol: "safari", title: "Open Safari Settings")
                        }
                        .buttonStyle(PressableStyle())
                        .tint(.primary)
                    }

                    if model.safariEnabled == false, model.isAuthorized {
                        Divider()

                        NoticeCard(
                            symbol: "lock.fill",
                            title: "Safari switch is off",
                            message: "Turn Netlock's Screen Time access off, toggle the extension, then grant access again."
                        )

                        SettingsPathRow(target: .screenTime)
                    }
                }

                CardGroup(
                    title: "Apps",
                    footer: "Locked apps can't be opened. iOS still allows them to be deleted."
                ) {
                    Button {
                        choose(.apps)
                    } label: {
                        CardRow(
                            symbol: "square.grid.2x2",
                            title: "Selected apps",
                            value: "\(model.lockedAppsCount)"
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(!model.isAuthorized)

                    Divider()

                    CardToggle(
                        symbol: "lock.fill",
                        title: "Lock selected apps",
                        isOn: appsLockedBinding,
                        isEnabled: model.isAuthorized
                    )
                }

                CardGroup(
                    title: "App limits",
                    footer: "Screen Time counts use and shields the chosen apps for the rest of the day after the limit. Limits reset at midnight."
                ) {
                    if model.limitRules.isEmpty {
                        Text("No daily limits set.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(model.limitRules) { rule in
                        HStack(spacing: 12) {
                            SymbolTile(symbol: "hourglass", tint: .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(rule.minutes) min a day")
                                    .font(.subheadline.weight(.semibold))
                                Text(rule.appCount == 1 ? "1 app" : "\(rule.appCount) apps")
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
                    }

                    Divider()

                    Button {
                        guard model.isAuthorized else { return }
                        showLimitPicker = true
                    } label: {
                        CardRow(
                            symbol: "plus",
                            title: "Add a daily limit",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)
                    .disabled(!model.isAuthorized)
                }

                CardGroup(
                    title: "Schedule",
                    footer: "Chosen apps are shielded during this window every day. A window can run past midnight (21:00 to 07:00)."
                ) {
                    CardToggle(
                        symbol: "calendar.badge.clock",
                        title: "Block apps on a schedule",
                        subtitle: "Every day from \(timeLabel(model.limitScheduleStart)) to \(timeLabel(model.limitScheduleEnd))",
                        isOn: scheduleOnBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    DatePicker(
                        "Starts",
                        selection: scheduleStartBinding,
                        displayedComponents: .hourAndMinute
                    )

                    DatePicker(
                        "Ends",
                        selection: scheduleEndBinding,
                        displayedComponents: .hourAndMinute
                    )

                    Divider()

                    Button {
                        chooseScheduleApps()
                    } label: {
                        CardRow(
                            symbol: "square.grid.2x2",
                            title: "Apps blocked",
                            value: "\(scheduleAppsCount)",
                            showsChevron: true
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)
                    .disabled(!model.isAuthorized)
                }

                CardGroup(
                    title: "Bedtime",
                    footer: "Every app is shielded during this window, except Netlock, Phone, FaceTime and Messages. A window can run past midnight (21:00 to 07:00)."
                ) {
                    CardToggle(
                        symbol: "moon.stars.fill",
                        title: "Bedtime mode",
                        subtitle: "Every day from \(timeLabel(model.bedtimeStart)) to \(timeLabel(model.bedtimeEnd))",
                        isOn: bedtimeOnBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    DatePicker(
                        "Starts",
                        selection: bedtimeStartBinding,
                        displayedComponents: .hourAndMinute
                    )

                    DatePicker(
                        "Ends",
                        selection: bedtimeEndBinding,
                        displayedComponents: .hourAndMinute
                    )
                }

                CardGroup(
                    title: "Daily limit",
                    footer: "Screen Time counts all apps for the day. When the device reaches the limit, every app is shielded until midnight, except Netlock, Phone, FaceTime and Messages."
                ) {
                    CardToggle(
                        symbol: "hourglass",
                        title: "Daily screen time limit",
                        subtitle: model.dailyLimitMinutes > 0
                            ? "\(model.dailyLimitMinutes) min a day"
                            : "Off",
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
                }

                CardGroup(
                    title: "Pause restrictions",
                    footer: "Pauses app limits, the schedule, bedtime and the daily limit for a while. Locked apps and the filter VPN stay on. A timed pause ends by itself, even while Netlock is closed."
                ) {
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

                CardGroup(
                    title: "Filtering",
                    footer: "Netlock's own VPN is the DNS filter. With Allow other VPNs on, another VPN can take over for up to 1 hour; then Netlock reconnects. Pause the filter to hand it over until you resume."
                ) {
                    StatusRow(
                        symbol: "lock.shield",
                        title: "Netlock filter VPN",
                        value: model.filterPaused
                            ? "Paused"
                            : (model.dnsEnabled
                                ? "Connected"
                                : (model.otherVPNAllowed
                                    ? "Other VPN (1 h)"
                                    : (model.vpnConnected ? "Other VPN" : "Off"))),
                        isOn: model.dnsEnabled
                    )

                    Divider()

                    StatusRow(
                        symbol: "globe",
                        title: "Browsers filtered",
                        value: model.browsersFiltered ? "Filtered" : "Not filtered",
                        isOn: model.browsersFiltered
                    )
                }

                CardGroup(
                    title: "This app",
                    footer: "The first two are on automatically and turning either off needs the parent PIN. The last one only ever makes protection less restrictive, so it needs none."
                ) {
                    CardToggle(
                        symbol: "trash.slash",
                        title: "Prevent Netlock from being deleted",
                        subtitle: "On by default",
                        isOn: removalBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    CardToggle(
                        symbol: "arrow.down.app",
                        title: "Block new app installs",
                        subtitle: "Nothing can be installed from the App Store",
                        isOn: installsBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    CardToggle(
                        symbol: "phone.arrow.up.right",
                        title: "Keep Phone and Messages usable",
                        subtitle: "Even while protection is down",
                        isOn: Binding(
                            get: { model.keepEssentialsOn },
                            set: { model.setKeepEssentials($0) }
                        )
                    )
                }
            }
            .refreshable { await model.reload() }
            .sheet(item: $pickerTarget) { target in
                AppPickerSheet(title: target.title, selection: model.appSelection) {
                    model.saveAppSelection($0)
                }
            }
            .sheet(isPresented: $showLimitPicker, onDismiss: {
                if pendingLimitSelection != nil {
                    limitMinutesText = "60"
                    showLimitMinutes = true
                }
            }) {
                AppPickerSheet(title: "Limit apps", selection: FamilyActivitySelection()) { selection in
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
                Text("How many minutes a day can these apps be used?")
            }
            .pinGate($pinRequest)
            .task { await model.refresh() }
        }
    }

    /// How many of the three Screen Time controls the system reports as on.
    private var controlsOn: Int {
        var count = 0
        if model.appsShielded { count += 1 }
        if model.browsersShielded { count += 1 }
        return count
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
