import FamilyControls
import SwiftUI

/// Ordered setup. Safari comes before Screen Time on purpose: iOS greys out
/// Safari extension switches while any app holds Screen Time access.
struct OnboardingView: View {
    @Environment(ProtectionModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @AppStorage("didCompleteOnboarding") private var didComplete = false
    /// When setup is reopened from the dashboard, pick up at the first missing
    /// layer instead of replaying the introduction and finished steps.
    var startAtFirstIncomplete = false
    /// Parent protecting their own phone: stays on one device and does not show the parent link step.
    var forOwnDevice = false

    private enum Step: Int, CaseIterable, Identifiable {
        case welcome, safari, screenTime, profile, dns, adult, apps, schedule, link, done

        var id: Int { rawValue }

        /// The hands-on steps, in order. Welcome and the summary are not counted.
        static let tasks: [Step] = [.safari, .screenTime, .profile, .dns, .adult, .apps, .schedule, .link]

        var isTask: Bool { Self.tasks.contains(self) }

        var taskNumber: Int? {
            guard let index = Self.tasks.firstIndex(of: self) else { return nil }
            return index + 1
        }

        var icon: String {
            switch self {
            case .welcome: "shield.lefthalf.filled"
            case .safari: "safari"
            case .screenTime: "hourglass"
            case .adult: "hand.raised.fill"
            case .dns: "network"
            case .profile: "checkmark.shield"
            case .apps: "lock.fill"
            case .schedule: "calendar.badge.clock"
            case .link: "person.badge.key.fill"
            case .done: "checkmark.shield.fill"
            }
        }

        var title: String {
            switch self {
            case .welcome: "Set up protection"
                    case .safari:
            "Turn on both Safari extensions"
            case .screenTime: "Allow Screen Time access"
            case .adult: "Filter adult websites"
            case .dns: "Turn on the filter VPN"
            case .profile: "Install the DNS profile"
            case .apps: "Lock apps (optional)"
            case .schedule: "Choose a schedule (optional)"
            case .link: "Set a parent PIN and link a parent"
            case .done: "You're all set"
            }
        }

        var subtitle: String {
            switch self {
            case .welcome:
                "Five layers keep adult content and VPNs off this iPhone. Everything runs on the device — nothing is sent anywhere."
            case .safari:
                "Do this step first. iOS greys out Safari extensions while an app has Screen Time access."
            case .screenTime:
                "Screen Time powers the web filter and app locks. Everything stays on this iPhone."
            case .adult:
                "Blocks adult websites in Safari and in browsers inside other apps. Keyword and search filtering are on by default."
            case .profile:
                "The DNS profile keeps encrypted, filtered DNS on when the filter VPN is off. It also works beside another VPN, as long as that VPN does not set its own DNS server. Parents can use it on their own phone too."
            case .dns:
                "Netlock can run a VPN that filters DNS inside it. This step is optional when the DNS profile is already active; the VPN adds Netlock's full built-in blocklist and the dead-man switch."
            case .apps:
                "Selected apps can't be opened while protection is on. This step is optional."
            case .schedule:
                "Set quiet hours, a daily time limit or a block schedule for chosen apps. Every part of this step is optional."
            case .link:
                "The PIN is required before protection can be turned off inside Netlock. Linking a parent phone is optional. A Screen Time passcode stops Settings being changed — set one here, or on the family organizer's iPhone."
            case .done:
                "Protection is running. You can change any layer later from the tabs in the app."
            }
        }

        /// What the companion says while this step is on screen.
        var encouragement: String {
            switch self {
            case .welcome: "Hi! Let's get you set up to be safer."
            case .safari: "First up, let's switch on the Safari blocker."
            case .screenTime: "This is what lets Netlock do its job."
            case .adult: "Let's keep adult sites out of reach."
            case .dns: "Netlock becomes the VPN, so nothing slips past the filter."
            case .profile: "One more layer: keep DNS filtered when the VPN is off or another VPN runs."
            case .apps: "Anything you'd rather lock away? Pick it here."
            case .schedule: "Pick quiet hours or a daily limit if you want them."
            case .link: "Almost done: set a PIN, and link a parent phone if you want one."
            case .done: "All set. This iPhone is safer now."
            }
        }
    }

    private enum PickerKind: String, Identifiable {
        case apps = "Lock Apps"
        var id: String { rawValue }
    }

    @State private var step: Step = .welcome
    @State private var picker: PickerKind?
    @State private var showPINSetup = false
    @State private var showFamilyLink = false
    @State private var pinRequest: PINRequest?
    @State private var didAutoEnableAdult = false
    /// Drives the direction of the step transition.
    @State private var isAdvancing = true
    @State private var didPosition = false

    var body: some View {
        VStack(spacing: 0) {
            topBar

            if step.isTask {
                progressStrip
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        Color.clear
                            .frame(height: 1)
                            .id("top")

                        VStack(alignment: .leading, spacing: 22) {
                            hero

                            content
                                .id(step)
                                .transition(
                                    reduceMotion
                                        ? .opacity
                                        : .push(from: isAdvancing ? .trailing : .leading)
                                )
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, step.isTask ? 20 : 28)
                    .padding(.bottom, 16)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: step) { _, _ in
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) {
                        proxy.scrollTo("top", anchor: .top)
                    }
                }
            }
        }
        .themeBackdrop()
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .sensoryFeedback(.selection, trigger: step)
        .sensoryFeedback(.success, trigger: step == .done) { _, isDone in isDone }
        .onChange(of: step) { _, newStep in
            guard newStep == .adult, !didAutoEnableAdult else { return }
            didAutoEnableAdult = true
            guard model.isAuthorized, !model.adultFilterOn else { return }
            Task { await model.setAdultFilter(true) }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await model.refresh()
                // Back from Settings or Safari on the profile step: check whether
                // the profile is now answering. The check pauses the tunnel for
                // a moment when it is running.
                if step == .profile, model.dnsProfileInstallRequested, !model.dnsProfileConfirmed {
                    await model.verifyDNSProfile()
                }
            }
        }
        .task {
            await model.refresh()
            guard startAtFirstIncomplete, !didPosition else { return }
            didPosition = true
            guard let first = firstIncompleteStep else { return }
            isAdvancing = true
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) { step = first }
        }
        .sheet(item: $picker) { kind in
            switch kind {
            case .apps:
                AppPickerSheet(title: kind.rawValue, selection: model.appSelection) {
                    model.saveAppSelection($0)
                }
            }
        }
        .sheet(isPresented: $showPINSetup) {
            PINSetupView(title: "Set Parent PIN") {
                Task { await model.refresh() }
            }
        }
        .sheet(isPresented: $showFamilyLink) {
            FamilyLinkSheet()
        }
        .pinGate($pinRequest)
        .task(id: step) {
            // The tunnel takes a moment to connect. Keep reading it back so the
            // step unlocks by itself instead of needing another tap.
            guard step == .dns || step == .profile else { return }
            for _ in 0..<20 {
                if step == .dns, model.dnsProtected { return }
                if step == .profile, model.dnsProfileConfirmed { return }
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                await model.refresh()
            }
        }
        .alert(
            "Netlock",
            isPresented: Binding(
                get: { model.message != nil },
                set: { if !$0 { model.dismissMessage() } }
            )
        ) {
            Button("OK", role: .cancel) { model.dismissMessage() }
        } message: {
            Text(model.message ?? "")
        }
    }

    /// The first layer, in setup order, that is still off. Optional app locks are
    /// only suggested once everything else is on.
    private var firstIncompleteStep: Step? {
        if model.safariEnabled != true || model.skinExtensionEnabled == false { return .safari }
        if !model.isAuthorized { return .screenTime }

        // The profile step is required for a child and optional for a parent's
        // own phone. When the profile is active, the filter VPN is optional.
        if !forOwnDevice, !model.dnsProfileConfirmed { return .profile }
        if !model.dnsProtected { return .dns }
        if !model.adultFilterOn { return .adult }
        if model.lockedAppsCount > 0, !model.appsShielded { return .apps }
        if !model.pinSet || !model.screenTimePasscodeConfirmed { return .link }
        return nil
    }

    // MARK: - Chrome

    /// Equal-width leading and trailing slots keep the step counter optically
    /// centred no matter how wide the Back and Skip labels are.
    private var topBar: some View {
        HStack(spacing: 12) {
            Group {
                if step != .welcome {
                    Button {
                        back()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 32, height: 32)
                            .background(Theme.surface, in: Circle())
                    }
                    .tint(.primary)
                    .accessibilityLabel("Back")
                }
            }
            .frame(width: 88, alignment: .leading)

            Spacer(minLength: 0)

            if let number = step.taskNumber {
                Text("\(number) of \(Step.tasks.count)")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Theme.surface, in: Capsule())
            }

            Spacer(minLength: 0)

            // No Skip. Setup is only protective once every layer is on, so the
            // slot stays empty to keep the step counter optically centred.
            Color.clear
                .frame(width: 88, height: 32)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    /// One tappable segment per task. The bar is a control, not a readout: a tap
    /// jumps to that step, and the fill morphs as the wizard moves.
    private var progressStrip: some View {
        HStack(spacing: 5) {
            ForEach(Step.tasks) { task in
                stepSegment(task)
            }
        }
        .animation(.snappy(duration: 0.4), value: step)
        .padding(.horizontal, 20)
        .padding(.bottom, 6)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Setup steps")
    }

    private func stepSegment(_ task: Step) -> some View {
        let isCurrent = task == step
        let isDone = task.rawValue < step.rawValue

        return Button {
            jump(to: task)
        } label: {
            ZStack {
                Capsule()
                    .fill(segmentFill(done: isDone, current: isCurrent))
                    .frame(height: isCurrent ? 9 : 5)
                    .overlay {
                        if isCurrent {
                            ShimmerOverlay()
                                .clipShape(Capsule())
                        }
                    }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Step \(task.taskNumber ?? 0) of \(Step.tasks.count), \(task.title)")
        .accessibilityValue(isCurrent ? "Current" : isDone ? "Done" : "Not started")
    }

    private func segmentFill(done: Bool, current: Bool) -> AnyShapeStyle {
        if current {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [Color.accentColor, Color.accentColor.opacity(0.55)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
        if done {
            return AnyShapeStyle(Color.accentColor.opacity(0.45))
        }
        return AnyShapeStyle(Theme.track)
    }

    /// Tapping backwards always works. Tapping forwards is held to the same rule
    /// as Continue, so the step bar can't be used to slip past a required block.
    private func jump(to target: Step) {
        guard target != step else { return }
        let all = Step.allCases
        guard let targetIndex = all.firstIndex(of: target),
              let currentIndex = all.firstIndex(of: step) else { return }
        let goingForward = targetIndex > currentIndex
        // Forward only ever means "the next step", never past one that is
        // still off; the strip is a shortcut, not a way around setup.
        guard !goingForward || (canAdvance && targetIndex == currentIndex + 1) else { return }

        isAdvancing = goingForward
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) {
            step = target
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                MascotFace(mood: .happy, size: 72)
                    .overlay(alignment: .bottomTrailing) {
                        stepBadge
                    }

                Text(step.encouragement)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        Theme.surface,
                        in: UnevenRoundedRectangle(
                            topLeadingRadius: 6,
                            bottomLeadingRadius: 18,
                            bottomTrailingRadius: 18,
                            topTrailingRadius: 18,
                            style: .continuous
                        )
                    )
                    .contentTransition(.opacity)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(step.title)
                    .font(.title2.bold())
                    .contentTransition(.opacity)
                    .fixedSize(horizontal: false, vertical: true)
                Text(step.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                LinearGradient(
                    colors: [heroTint.opacity(0.20), heroTint.opacity(0.04)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [heroTint.opacity(0.16), .clear],
                    center: .topLeading,
                    startRadius: 2,
                    endRadius: 280
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                .strokeBorder(heroTint.opacity(0.16), lineWidth: 1)
        }
        .animation(.smooth(duration: 0.45), value: step)
    }

    private var heroTint: Color {
        step == .done ? Theme.accent : .accentColor
    }

    /// A small badge on the companion's shoulder carrying the step's symbol, so
    /// the icon morphs in place as the wizard moves on.
    private var stepBadge: some View {
        Image(systemName: step.icon)
            .font(.system(.caption2, weight: .bold))
            .foregroundStyle(heroTint)
            .frame(width: 24, height: 24)
                                .background(Theme.surface, in: Circle())
            .overlay {
                Circle()
                    .strokeBorder(.primary.opacity(0.06), lineWidth: 1)
            }
            .contentTransition(.symbolEffect(.replace))
            .offset(x: 3, y: 3)
    }

    // MARK: - Steps

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome: welcomeContent
        case .safari: safariContent
        case .screenTime: screenTimeContent
        case .adult: adultContent
        case .dns: dnsContent
        case .profile: profileContent
        case .apps: appsContent
        case .schedule: scheduleContent
        case .link: pinAndLinkContent
        case .done: doneContent
        }
    }

    private var welcomeContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                layerLine("safari.fill", "Safari blocker")
                Divider()
                layerLine("hand.raised.fill", "Adult content filter")
                Divider()
                layerLine("lock.shield.fill", "Filter VPN")
                Divider()
                layerLine("checkmark.shield", "DNS profile")
                Divider()
                layerLine("shield.slash.fill", "VPN apps")
                Divider()
                layerLine("lock.fill", "App locks (optional)")
            }

            Label("Takes about two minutes", systemImage: "clock")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var safariContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                safariRow(
                    "Content blocker",
                    value: model.safariEnabled == true ? "Enabled" : "Not enabled",
                    isOn: model.safariEnabled,
                    identifier: SafariBlockerController.identifier
                )
                Divider()
                safariRow(
                    "Skin filter",
                    value: model.skinExtensionEnabled == true ? "Enabled" : "Not enabled",
                    isOn: model.skinExtensionEnabled,
                    identifier: SafariBlockerController.skinIdentifier
                )
            }

            secondaryButton("Check again", systemImage: "arrow.clockwise") {
                Task { await model.refresh() }
            }

            note(SystemSettings.canOpenSafariExtensions
                ? "Tap an extension to open its settings. Turn it on, set it to Allow on All Websites, then come back and tap Check again."
                : "Open Settings → Safari → Extensions. Turn on both Netlock extensions, set each one to Allow on All Websites, then come back and tap Check again.")
        }
    }

    private var screenTimeContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                statusLine(
                    "Access",
                    value: model.isAuthorized ? "Allowed" : "Not allowed",
                    isOn: model.isAuthorized
                )
            }

            if model.isAuthorized {
                Label("Access granted", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 4)
            } else {
                primaryButton("Allow Screen Time Access", systemImage: "checkmark.shield") {
                    Task { await model.authorize(as: .individual) }
                }
                secondaryButton("Set up for a child") {
                    Task { await model.authorize(as: .child) }
                }
                note("Choose the option that matches who this iPhone is for.")
            }
        }
    }

    private var adultContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                Toggle(isOn: adultBinding) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Adult websites")
                            .font(.subheadline.weight(.semibold))
                        Text("Safari, Chrome and other in-app browsers")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(!model.isAuthorized)
            }

            if !model.isAuthorized {
                note("Allow Screen Time access first. Go back a step if you skipped it.")
            }
        }
    }

    private var dnsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "lock.shield")
                        .font(.subheadline)
                        .foregroundStyle(.tint)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.profileDNSActive ? "DNS is already filtered" : "Netlock becomes the VPN")
                            .font(.subheadline.weight(.semibold))
                        Text(model.profileDNSActive
                            ? "The DNS profile covers every app, and applies your blocked sites and words. The filter VPN is optional and adds the full built-in blocklist."
                            : "Every app's DNS goes through it, so blocked sites fail everywhere. With the DNS profile on, the filter VPN is optional.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Divider()

                statusLine(
                    "DNS filter",
                    value: dnsFilterValue,
                    isOn: model.dnsProtected
                )
                statusLine(
                    "Resolver",
                    value: model.dnsProvider.name,
                    isOn: model.dnsProtected
                )
            }

            if model.dnsProtected {
                Label(
                    model.profileDNSActive ? "Filtered by the DNS profile" : "Filtering every app",
                    systemImage: "checkmark.circle.fill"
                )
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 4)
            } else {
                primaryButton("Turn On Filter VPN", systemImage: "lock.shield") {
                    Task { await model.installDNS() }
                }

                note("iOS asks once for permission to add Netlock under VPN settings. You can also skip this and use the DNS profile only.")
            }
        }
    }

    private var profileContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                statusLine(
                    "DNS profile",
                    detail: model.dnsProfileConfirmed ? "Installed on this iPhone" : "Keeps DNS filtered without the VPN",
                    value: profileStateValue,
                    isOn: model.dnsProfileConfirmed
                )
            }

            if model.dnsProfileConfirmed {
                Label("Installed and filtering DNS", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 4)
            } else {
                primaryButton("Install DNS Profile", systemImage: "arrow.down.circle") {
                    model.noteDNSProfileInstallRequested()
                    model.syncProfileRules()
                    if let url = ProfileInstaller.installURL(workerURL: model.family.workerURL) {
                        openURL(url)
                    }
                }
            }

            secondaryButton("Check again", systemImage: "arrow.clockwise") {
                Task { await model.verifyDNSProfile() }
            }
            .disabled(model.isWorking)

            note("Approve the profile in Settings → Profile Downloaded, then come back. After that the filter VPN is optional: DNS stays filtered when the VPN is off or another VPN runs.")
            if forOwnDevice {
                note("This step is optional on your own phone. Tap Continue to skip it.")
            }
        }
    }

    private var profileStateValue: String {
        if model.profileDNSActive { return "Active" }
        if model.dnsProfileSeen { return model.dnsEnabled ? "Installed" : "Not active" }
        if model.dnsProfileInstallRequested { return "Not confirmed" }
        return "Not installed"
    }

    private var dnsFilterValue: String {
        if model.dnsEnabled { return "Filter VPN" }
        if model.profileDNSActive { return "DNS profile" }
        if model.tunnelConnecting { return "Connecting" }
        return "Off"
    }

    private var appsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                selectionLine(title: "Apps to lock", count: model.lockedAppsCount) {
                    picker = .apps
                }
                .disabled(!model.isAuthorized)

                Divider()

                Toggle(isOn: appsBinding) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Lock selected apps")
                            .font(.subheadline.weight(.semibold))
                        Text("They can't be opened on this iPhone")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(!model.isAuthorized || model.lockedAppsCount == 0)
            }

            note("App locking is optional. Tap Continue without choosing any apps.")
        }
    }

    private var scheduleContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                CardToggle(
                    symbol: "moon.stars.fill",
                    title: "Quiet hours",
                    subtitle: "Blocks chosen apps and most other apps at night",
                    isOn: Binding(
                        get: { model.bedtimeOn },
                        set: { model.setBedtime(on: $0) }
                    )
                )

                Divider()

                CardToggle(
                    symbol: "hourglass",
                    title: "Daily screen time limit",
                    subtitle: model.dailyLimitMinutes > 0 ? "\(model.dailyLimitMinutes) minutes a day" : "Two hours a day",
                    isOn: Binding(
                        get: { model.dailyLimitMinutes > 0 },
                        set: { model.setDailyLimit(minutes: $0 ? 120 : nil) }
                    )
                )

                Divider()

                CardToggle(
                    symbol: "calendar.badge.clock",
                    title: "Block chosen apps on a schedule",
                    subtitle: "Uses the apps picked for limits",
                    isOn: Binding(
                        get: { model.limitScheduleOn },
                        set: { model.setLimitSchedule(on: $0) }
                    )
                )
            }

            note("All of these are optional. You can change the times later in the Blockers tab.")
        }
    }

    @ViewBuilder
    private var pinAndLinkContent: some View {
        pinContent
        if !forOwnDevice {
            linkContent
        }
    }

    private var linkContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                statusLine(
                    "Parent phone",
                    value: model.family.linked ? (model.family.parentName ?? "Linked") : "Not linked",
                    isOn: model.family.linked ? true : nil
                )
            }

            if model.family.linked {
                Label("Linked and synced with a parent", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 4)
            } else {
                primaryButton("Link to a Parent", systemImage: "person.2.fill") {
                    showFamilyLink = true
                }
                note("Tap Link to a Parent to get an 8-character code, then type that code in Netlock Parent. Skip this step if you do not want a parent phone to manage this iPhone.")
            }
        }
    }

    private var pinContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                statusLine(
                    "Parent PIN",
                    value: model.pinSet ? "Set" : "Not set",
                    isOn: model.pinSet
                )
            }

            if model.pinSet {
                note("Parent PIN is set. Change it in Settings.")
            } else {
                primaryButton("Set a Parent PIN", systemImage: "key.fill") {
                    showPINSetup = true
                }
            }

            card {
                CardToggle(
                    symbol: "hourglass",
                    title: "Screen Time passcode",
                    subtitle: "Set by you, or by a family organizer",
                    isOn: passcodeBinding
                )

                Divider()

                SettingsPathRow(target: .screenTime)
            }

            note("Turn the switch on once a passcode is set. Without one, the filters can be turned off in Settings, and the app can then be deleted.")
        }
    }

    private var doneContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            CompletionBadge()
                .frame(maxWidth: .infinity)
                .padding(.bottom, 4)

            card {
                checkLine("Safari blocker", model.safariEnabled == true && model.skinExtensionEnabled != false)
                Divider()
                checkLine("Adult content filter", model.isAuthorized && model.adultFilterOn)
                Divider()
                checkLine("DNS filter", model.dnsProtected)
                Divider()
                checkLine("Parent PIN", model.pinSet)
                Divider()
                checkLine("Screen Time passcode", model.screenTimePasscodeConfirmed)
            }

            note("Every line above has to be on before setup can finish.")
        }
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(spacing: 10) {
            Button(action: advance) {
                Text(primaryTitle)
                    .font(.headline)
                    .contentTransition(.opacity)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .setupButton(prominent: true)
            .disabled(!canAdvance)
            .animation(.smooth(duration: 0.3), value: primaryTitle)

            if step == .welcome {
                Text("Required steps have to be finished — protection only works with all of them on.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Theme.card, ignoresSafeAreaEdges: .bottom)
    }

    private var primaryTitle: String {
        guard canAdvance else { return blockedTitle }
        return switch step {
        case .welcome: "Start"
        case .done: "Finish"
        default: "Continue"
        }
    }

    /// Says what is still missing instead of leaving a dead "Continue" button.
    private var blockedTitle: String {
        switch step {
                case .safari:
            "Turn on both Safari extensions"
        case .screenTime: "Allow Screen Time access"
        case .adult: "Turn on adult filtering"
        case .dns: "Turn on DNS filtering"
        case .profile: "Install the DNS profile"
        case .apps: "Continue"
        case .schedule: "Continue"
        case .link: model.pinSet ? "Set a Screen Time passcode" : "Set a parent PIN"
        case .done: "Finish every step to continue"
        case .welcome: "Continue"
        }
    }

    /// Every step is required. The app is only protective when all of these
    /// layers are really on, so none of them can be tapped past.
    private var canAdvance: Bool {
        switch step {
        case .welcome:
            return true
        case .safari:
            return model.safariEnabled == true && model.skinExtensionEnabled != false
        case .screenTime:
            return model.isAuthorized
        case .adult:
            return model.adultFilterOn
        case .dns:
            return model.dnsProtected
        case .profile:
            return forOwnDevice || model.dnsProfileConfirmed
        case .apps:
            // Optional: the parent may skip locking any apps.
            return true
        case .schedule:
            // Optional: every part of the schedule can stay off.
            return true
        case .link:
            // The PIN is required; linking a parent phone stays optional.
            return model.pinSet && model.screenTimePasscodeConfirmed
        case .done:
            return allTasksComplete
        }
    }

    /// What Finish checks — the same list the summary on the last screen shows.
    private var allTasksComplete: Bool {
        (model.safariEnabled == true && model.skinExtensionEnabled != false)
            && model.isAuthorized
            && model.adultFilterOn
            && model.dnsProtected
            && model.pinSet
            && model.screenTimePasscodeConfirmed
    }

    /// The passcode switch writes straight through: iOS cannot confirm the
    /// passcode itself, so the parent's answer is the only record there is.
    private var passcodeBinding: Binding<Bool> {
        Binding(
            get: { model.screenTimePasscodeConfirmed },
            set: { model.setScreenTimePasscodeConfirmed($0) }
        )
    }

    private func advance() {
        guard canAdvance else { return }
        guard step != .done else {
            finish()
            return
        }
        let all = Step.allCases
        if let index = all.firstIndex(of: step), index + 1 < all.count {
            isAdvancing = true
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) {
                step = all[index + 1]
            }
        }
    }

    private func back() {
        let all = Step.allCases
        if let index = all.firstIndex(of: step), index > 0 {
            isAdvancing = false
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) {
                step = all[index - 1]
            }
        }
    }

    /// The only way out of setup, and only once every layer is actually on.
    private func finish() {
        guard allTasksComplete else { return }
        didComplete = true
        Task { await model.refresh() }
        dismiss()
    }

    // MARK: - Pieces

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sectionCard()
    }

    /// One Safari extension row. Tapping the row opens that extension's own
    /// settings page when iOS supports the deep link.
    @ViewBuilder
    private func safariRow(
        _ title: String,
        value: String,
        isOn: Bool?,
        identifier: String
    ) -> some View {
        if SystemSettings.canOpenSafariExtensions {
            Button {
                SystemSettings.openSafariExtensions(for: identifier) {
                    model.message = "Safari settings did not open. Open Settings → Apps → Safari → Extensions, turn on Netlock, then come back and tap Check again."
                }
            } label: {
                HStack(spacing: 10) {
                    statusLine(title, value: value, isOn: isOn)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            statusLine(title, value: value, isOn: isOn)
        }
    }

    private func statusLine(
        _ title: String,
        detail: String? = nil,
        value: String,
        isOn: Bool? = nil
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(color(for: isOn))
                .animation(.snappy, value: isOn)
        }
    }

    private func color(for isOn: Bool?) -> Color {
        switch isOn {
        case true: Theme.accent
        case false: .red
        case nil: .secondary
        }
    }

    private func selectionLine(
        title: String,
        count: Int,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(count == 0 ? "None selected" : "\(count) selected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    private func layerLine(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline)
                .foregroundStyle(.tint)
                .frame(width: 22)
            Text(title)
                .font(.subheadline.weight(.semibold))
        }
    }

    private func checkLine(_ title: String, _ passed: Bool) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 8)
            Text(passed ? "Done" : "Not yet")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(passed ? Theme.accent : Theme.red)
        }
    }

    private func primaryButton(
        _ title: String,
        systemImage: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .setupButton(prominent: true)
    }

    private func secondaryButton(
        _ title: String,
        systemImage: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .setupButton()
    }

    private func note(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .font(.footnote)
            Text(text)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.secondary)
    }

    // MARK: - Bindings

    private var adultBinding: Binding<Bool> {
        Binding(
            get: { model.adultFilterOn },
            set: { value in
                gate(isOff: !value, title: "Enter your parent PIN to turn off adult content filtering.") {
                    await model.setAdultFilter(value)
                }
            }
        )
    }

    private var appsBinding: Binding<Bool> {
        Binding(
            get: { model.appsShielded },
            set: { value in
                gate(isOff: !value, title: "Enter your parent PIN to unlock apps.") {
                    await model.setAppsLocked(value)
                }
            }
        )
    }

    private func gate(isOff: Bool, title: String, action: @escaping () async -> Void) {
        guard isOff, model.pinSet else {
            Task { await action() }
            return
        }
        pinRequest = PINRequest(title: title) { await action() }
    }
}
