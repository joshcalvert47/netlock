import FamilyControls
import SwiftUI

/// Ordered setup. Safari comes before Screen Time on purpose: iOS greys out
/// Safari extension switches while any app holds Screen Time access.
struct OnboardingView: View {
    @Environment(ProtectionModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("didCompleteOnboarding") private var didComplete = false
    /// When setup is reopened from the dashboard, pick up at the first missing
    /// layer instead of replaying the introduction and finished steps.
    var startAtFirstIncomplete = false

    private enum Step: Int, CaseIterable, Identifiable {
        case welcome, safari, screenTime, adult, dns, browsers, apps, pin, done

        var id: Int { rawValue }

        /// The hands-on steps, in order. Welcome and the summary are not counted.
        static let tasks: [Step] = [.safari, .screenTime, .adult, .dns, .browsers, .apps, .pin]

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
            case .browsers: "globe"
            case .apps: "lock.fill"
            case .pin: "person.badge.key.fill"
            case .done: "checkmark.shield.fill"
            }
        }

        var title: String {
            switch self {
            case .welcome: "Set up protection"
            case .safari: "Turn on the Safari blocker"
            case .screenTime: "Allow Screen Time access"
            case .adult: "Filter adult websites"
            case .dns: "Turn on the filter VPN"
            case .browsers: "Block other browsers"
            case .apps: "Lock apps"
            case .pin: "Set a parent PIN"
            case .done: "You're all set"
            }
        }

        var subtitle: String {
            switch self {
            case .welcome:
                "Six layers keep adult content, other browsers and VPNs off this iPhone. Everything runs on the device — nothing is sent anywhere."
            case .safari:
                "Do this step first. iOS greys out Safari extensions while an app has Screen Time access."
            case .screenTime:
                "Screen Time powers the web filter, app locks and browser blocking. Everything stays on this iPhone."
            case .adult:
                "Blocks adult websites in Safari and in browsers inside other apps."
            case .dns:
                "Netlock runs the VPN connection itself and filters DNS inside it, so every app is covered — and another VPN can't take its place."
            case .browsers:
                "Browsers other than Safari skip Safari's blocker. Pick every browser on this iPhone except Safari."
            case .apps:
                "Selected apps can't be opened while protection is on."
            case .pin:
                "The PIN is required before protection can be turned off inside Netlock. Also set a Screen Time passcode so Settings can't be changed."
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
            case .browsers: "Other browsers skip the filter, so let's block them."
            case .apps: "Anything you'd rather lock away? Pick it here."
            case .pin: "Last step: a PIN only a parent knows."
            case .done: "All set. This iPhone is safer now."
            }
        }
    }

    private enum PickerKind: String, Identifiable {
        case browsers = "Block Browsers"
        case apps = "Lock Apps"
        var id: String { rawValue }
    }

    @State private var step: Step = .welcome
    @State private var picker: PickerKind?
    @State private var showPINSetup = false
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
        .background(Color(.systemGroupedBackground))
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
            Task { await model.refresh() }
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
            case .browsers:
                AppPickerSheet(title: kind.rawValue, selection: model.browserSelection) { selection in
                    model.saveBrowserSelection(selection)
                    // Picking browsers is the whole intent of this step, so switch
                    // the lock on instead of making the parent flip a second switch.
                    if !selection.applicationTokens.isEmpty || !selection.categoryTokens.isEmpty {
                        guard !model.browsersShielded else { return }
                        Task { await model.setBrowsersLocked(true) }
                    }
                }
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
        .pinGate($pinRequest)
        .task(id: step) {
            // The tunnel takes a moment to connect. Keep reading it back so the
            // step unlocks by itself instead of needing another tap.
            guard step == .dns else { return }
            for _ in 0..<20 {
                if model.dnsEnabled { return }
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
        if model.safariEnabled != true { return .safari }
        if !model.isAuthorized { return .screenTime }
        if !model.adultFilterOn { return .adult }
        if !(model.dnsInstalled && model.dnsEnabled) { return .dns }
        if model.blockedBrowsersCount == 0 || !model.browsersShielded || !model.unblockedBrowsers.isEmpty { return .browsers }
        if model.lockedAppsCount == 0 || !model.appsShielded { return .apps }
        if !model.pinSet { return .pin }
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
                            .background(Color(.secondarySystemGroupedBackground), in: Circle())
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
                    .background(Color(.secondarySystemGroupedBackground), in: Capsule())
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
        return AnyShapeStyle(Color(.systemFill))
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
                        Color(.secondarySystemGroupedBackground),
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
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(heroTint.opacity(0.16), lineWidth: 1)
        }
        .animation(.smooth(duration: 0.45), value: step)
    }

    private var heroTint: Color {
        step == .done ? .green : .accentColor
    }

    /// A small badge on the companion's shoulder carrying the step's symbol, so
    /// the icon morphs in place as the wizard moves on.
    private var stepBadge: some View {
        Image(systemName: step.icon)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(heroTint)
            .frame(width: 24, height: 24)
            .background(Color(.secondarySystemGroupedBackground), in: Circle())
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
        case .browsers: browsersContent
        case .apps: appsContent
        case .pin: pinContent
        case .done: doneContent
        }
    }

    private var welcomeContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                layerLine("safari.fill", "Safari blocker", "Adult and phishing sites")
                Divider()
                layerLine("hand.raised.fill", "Adult content filter", "Safari and in-app browsers")
                Divider()
                layerLine("lock.shield.fill", "Filter VPN", "Every app's internet traffic")
                Divider()
                layerLine("globe", "Only Safari", "Other browsers blocked")
                Divider()
                layerLine("shield.slash.fill", "VPN apps", "Blocked while DNS is on")
                Divider()
                layerLine("lock.fill", "App locks", "Optional")
            }

            Label("Takes about two minutes", systemImage: "clock")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var safariContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                statusLine(
                    "Content blocker",
                    value: model.safariEnabled == true ? "Enabled" : "Not enabled",
                    isOn: model.safariEnabled
                )
            }

            if SystemSettings.canOpenSafariExtensions {
                primaryButton("Open Safari Settings", systemImage: "arrow.up.forward.app") {
                    SystemSettings.openSafariExtensions()
                }
            }
            secondaryButton("Check again", systemImage: "arrow.clockwise") {
                Task { await model.refresh() }
            }

            note("Turn on Netlock under Safari → Extensions, then come back here.")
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
                    .foregroundStyle(.green)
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
                        Text("Netlock becomes the VPN")
                            .font(.subheadline.weight(.semibold))
                        Text("Every app's DNS goes through it, so blocked sites fail everywhere. Other VPN apps can't run at the same time.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Divider()

                statusLine(
                    "Tunnel",
                    value: model.dnsEnabled
                        ? "Connected"
                        : model.tunnelConnecting ? "Connecting" : "Off",
                    isOn: model.dnsEnabled
                )
                statusLine(
                    "Resolver",
                    value: model.dnsProvider.name,
                    isOn: model.dnsEnabled
                )
            }

            if model.dnsEnabled {
                Label("Filtering every app", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 4)
            } else {
                primaryButton("Turn On Filter VPN", systemImage: "lock.shield") {
                    Task { await model.installDNS() }
                }

                note("iOS asks once for permission to add Netlock under VPN settings. After that the tunnel stays on by itself.")
            }

            if !model.detectedVPNs.isEmpty {
                card {
                    HStack {
                        Text("VPN apps on this iPhone")
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 8)
                        Text("\(model.detectedVPNs.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    ForEach(model.detectedVPNs) { app in
                        HStack(spacing: 12) {
                            Image(systemName: app.symbol)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            Text(app.name)
                                .font(.subheadline.weight(.semibold))
                            Spacer(minLength: 8)
                            Text("Remove")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.red)
                        }
                    }

                    secondaryButton("Check again", systemImage: "arrow.clockwise") {
                        Task { await model.refresh() }
                    }
                }

                note("Delete these apps from the Home Screen. They install again in seconds and a VPN app can take DNS from the filter even while shielded, so none can stay.")
            }
        }
    }

    private var browsersContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                selectionLine(title: "Browsers to block", count: model.blockedBrowsersCount) {
                    picker = .browsers
                }
                .disabled(!model.isAuthorized)

                Divider()

                Toggle(isOn: browsersBinding) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Only Safari")
                            .font(.subheadline.weight(.semibold))
                        Text("Block every selected browser")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(!model.isAuthorized)
            }

            if !model.detectedBrowsers.isEmpty {
                card {
                    HStack {
                        Text("Found on this iPhone")
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 8)
                        Text("\(model.detectedBrowsers.count - model.unblockedBrowsers.count) of \(model.detectedBrowsers.count) blocked")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    ForEach(model.detectedBrowsers) { browser in
                        HStack(spacing: 12) {
                            Image(systemName: browser.symbol)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            Text(browser.name)
                                .font(.subheadline.weight(.semibold))
                            Spacer(minLength: 8)
                            Text(model.isBlocked(browser) ? "Blocked" : "Allowed")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(model.isBlocked(browser) ? Color.green : Color.red)
                        }
                    }

                    if !model.unblockedBrowsers.isEmpty {
                        secondaryButton("Block all found browsers", systemImage: "shield.lefthalf.filled") {
                            model.blockDetectedBrowsers()
                        }
                        .disabled(!model.isAuthorized)
                    }
                }
            }

            if !model.unblockedBrowsers.isEmpty {
                note("These browsers are installed on this iPhone and can open any site. Block them to continue.")
            } else if model.blockedBrowsersCount == 0 {
                note("Select at least one browser to continue. Safari is never blocked.")
            } else {
                note("Safari is never blocked. Everything else stays out of reach.")
            }
        }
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

            note("Lock at least one app. Every step is required, so this one is too.")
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

                Divider()

                HStack(spacing: 12) {
                    Image(systemName: "hourglass")
                        .font(.title3)
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Screen Time passcode")
                            .font(.subheadline.weight(.semibold))
                        Text("Stops changes from the Settings app")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            primaryButton(model.pinSet ? "Change Parent PIN" : "Set a Parent PIN", systemImage: "key.fill") {
                showPINSetup = true
            }
            card {
                SettingsPathRow(target: .screenTime)
            }

            note("Without a Screen Time passcode, the filters can be turned off in Settings.")
        }
    }

    private var doneContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            CompletionBadge()
                .frame(maxWidth: .infinity)
                .padding(.bottom, 4)

            card {
                checkLine("Safari blocker", model.safariEnabled == true)
                Divider()
                checkLine("Adult content filter", model.isAuthorized && model.adultFilterOn)
                Divider()
                checkLine("Filter VPN", model.dnsInstalled && model.dnsEnabled)
                Divider()
                checkLine("Only Safari", model.browsersShielded)
                Divider()
                checkLine("VPN apps blocked", model.isVPNLayerActive)
                Divider()
                checkLine("Parent PIN", model.pinSet)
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
                Text("Every step has to be finished — protection only works with all of them on.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, ignoresSafeAreaEdges: .bottom)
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
        case .safari: "Turn on the Safari blocker"
        case .screenTime: "Allow Screen Time access"
        case .adult: "Turn on adult filtering"
        case .dns:
            model.dnsEnabled
                ? "Remove every VPN app first"
                : "Turn on the filter VPN"
        case .browsers:
            model.unblockedBrowsers.isEmpty
                ? "Select browsers to continue"
                : "Block every browser to continue"
        case .apps: "Lock at least one app"
        case .pin: "Set a parent PIN"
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
            return model.safariEnabled == true
        case .screenTime:
            return model.isAuthorized
        case .adult:
            return model.adultFilterOn
        case .dns:
            return model.dnsInstalled && model.dnsEnabled && model.detectedVPNs.isEmpty
        case .browsers:
            guard model.isAuthorized else { return false }
            guard !model.detectedBrowsers.isEmpty else { return model.blockedBrowsersCount > 0 }
            return model.unblockedBrowsers.isEmpty && model.browsersShielded
        case .apps:
            return model.lockedAppsCount > 0 && model.appsShielded
        case .pin:
            return model.pinSet
        case .done:
            return allTasksComplete
        }
    }

    /// What Finish checks — the same list the summary on the last screen shows.
    private var allTasksComplete: Bool {
        model.safariEnabled == true
            && model.isAuthorized
            && model.adultFilterOn
            && model.dnsInstalled
            && model.dnsEnabled
            && model.detectedVPNs.isEmpty
            && model.blockedBrowsersCount > 0
            && model.browsersShielded
            && model.unblockedBrowsers.isEmpty
            && model.lockedAppsCount > 0
            && model.appsShielded
            && model.pinSet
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
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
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
        case true: .green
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

    private func layerLine(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline)
                .foregroundStyle(.tint)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func checkLine(_ title: String, _ passed: Bool) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 8)
            Text(passed ? "Done" : "Not yet")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(passed ? Color.green : Color.red)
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

    private var browsersBinding: Binding<Bool> {
        Binding(
            get: { model.browsersShielded },
            set: { value in
                gate(isOff: !value, title: "Enter your parent PIN to allow other browsers.") {
                    await model.setBrowsersLocked(value)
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
