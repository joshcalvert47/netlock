import SwiftUI
import UIKit
import UserNotifications

struct ParentSettingsView: View {
    @Environment(ParentModel.self) private var model
    @Environment(ProtectionModel.self) private var protection
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var showDisconnect = false
    @State private var showDeleteFamily = false
    @State private var invite: ParentInvite?
    @State private var inviteWorking = false
    @State private var authStatus: UNAuthorizationStatus = .notDetermined
    @AppStorage("protectThisPhone") private var protectThisPhone = false
    @AppStorage("didCompleteOnboarding") private var didCompleteOwnSetup = false
    @AppStorage("appMode") private var appMode = AppMode.parent
    @AppStorage("didCompleteParentOnboarding") private var didCompleteParentOnboarding = false
    @State private var showDisableProtection = false
    @State private var showResetConfirm = false
    @State private var resetPINRequest: PINRequest?
    @State private var resetWorking = false
    @State private var showResetParents = false
    @State private var redeemCode = ""
    @State private var redeemWorking = false
    @State private var redeemError: String?
    @State private var redeemSuccess: String?
    @State private var showOwner = false
    @State private var ownerTapCount = 0
    @State private var lastOwnerTap = Date.distantPast

    private var authText: String {
        switch authStatus {
        case .authorized: return "Allowed"
        case .denied: return "Denied"
        case .provisional: return "Quiet"
        case .ephemeral: return "Temporary"
        case .notDetermined: return "Not asked yet"
        @unknown default: return "Unknown"
        }
    }

    private var authIsOn: Bool {
        authStatus == .authorized || authStatus == .provisional || authStatus == .ephemeral
    }

    var body: some View {
        NavigationStack {
            ParentScreenScaffold(
                symbol: "gearshape.fill",
                title: "Settings",
                subtitle: model.isPaired ? "Parent phone linked" : "No parent link yet",
                isRefreshing: model.isRefreshing,
                onRefresh: { Task { await model.refresh() } }
            ) {
                // MARK: This phone
                ParentCardGroup(
                    title: "This phone",
                    footer: "Protection on this phone stays on this phone and is guarded by your PIN. When it is on, use the Protection tab to change it."
                ) {
                    Toggle(isOn: Binding(
                        get: { protectThisPhone },
                        set: { on in
                            if on {
                                protectThisPhone = true
                            } else {
                                showDisableProtection = true
                            }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Protect this phone too")
                                .font(.system(.callout, weight: .bold))
                                .foregroundStyle(ParentTheme.ink)
                            Text(protectThisPhone ? (didCompleteOwnSetup ? "Filter on this phone is on" : "Finish setup to turn filtering on") : "Off")
                                .font(.system(.caption, weight: .semibold))
                                .foregroundStyle(ParentTheme.body)
                        }
                    }
                    .tint(ParentTheme.accent)
                }

                // MARK: Notifications
                ParentCardGroup(
                    title: "Notifications",
                    footer: "iOS asks for permission the first time the app opens. You can change it in the Settings app."
                ) {
                    ParentNoticeCard(
                        symbol: "bell.badge.fill",
                        tint: ParentTheme.accent,
                        title: "Child alerts",
                        message: "This phone sends a notification when a child phone changes a setting, enters a wrong PIN, loses protection, or asks for a site. Push arrives at once when the server has push keys; otherwise the app checks on open and on background refresh."
                    )
                    Divider()
                    ParentStatusRow(
                        symbol: "bell.fill",
                        title: "Permission",
                        value: authText,
                        isOn: authIsOn
                    )
                    Divider()
                    ParentStatusRow(
                        symbol: "antenna.radiowaves.left.and.right",
                        title: "Push",
                        value: model.pushRegistered ? "On" : "Polling fallback",
                        isOn: model.pushRegistered
                    )
                    Divider()
                    Button {
                        openURL(URL(string: UIApplication.openSettingsURLString)!)
                    } label: {
                        ParentCardRow(
                            symbol: "gearshape",
                            title: "Open Notification Settings"
                        )
                    }
                    .buttonStyle(ParentPressableStyle())
                    .tint(.primary)
                    Divider()
                    Button {
                        ParentNotifier.requestAuthorization()
                        Task { await refreshAuthStatus() }
                    } label: {
                        ParentCardRow(
                            symbol: "arrow.clockwise",
                            title: "Register for Push",
                            value: model.pushRegistered ? "On" : "Register",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(ParentPressableStyle())
                    .tint(.primary)
                }

                // MARK: Alert filters
                ParentCardGroup(
                    title: "Alert filters",
                    footer: "Choose which child alerts notify this phone. The server uses these choices for push, and this phone uses them for in-app alerts."
                ) {
                    ParentCardToggle(
                        symbol: "bubble.left.and.bubble.right.fill",
                        title: "Site and change requests",
                        isOn: alertBinding(["request"])
                    )
                    Divider()
                    ParentCardToggle(
                        symbol: "slider.horizontal.3",
                        title: "Setting changes",
                        isOn: alertBinding(["setting", "parent"])
                    )
                    Divider()
                    ParentCardToggle(
                        symbol: "key.slash",
                        title: "Wrong PIN",
                        isOn: alertBinding(["pin"])
                    )
                    Divider()
                    ParentCardToggle(
                        symbol: "exclamationmark.triangle.fill",
                        tint: ParentTheme.orange,
                        title: "Protection trouble",
                        isOn: alertBinding(["tamper"])
                    )
                    Divider()
                    ParentCardToggle(
                        symbol: "link.badge.plus",
                        tint: ParentTheme.red,
                        title: "Unlink requests",
                        isOn: alertBinding(["unlink"])
                    )
                }

                // MARK: Family
                if model.isPaired {
                    ParentCardGroup(
                        title: "Family",
                        footer: "An invite code links another parent phone to this family. It works once and expires after 10 minutes. Reset other links if a parent phone is lost."
                    ) {
                        if let invite {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(spacedCode(invite.code))
                                    .font(.system(.largeTitle, design: .monospaced, weight: .bold))
                                    .foregroundStyle(ParentTheme.accent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(ParentTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .textSelection(.enabled)
                                    .accessibilityLabel("Invite code \(invite.code.map(String.init).joined(separator: " "))")
                                TimelineView(.periodic(from: .now, by: 1)) { _ in
                                    let left = max(0, Int(invite.expiresAt.timeIntervalSinceNow.rounded(.up)))
                                    Text(left > 0
                                         ? String(format: "Code expires in %d:%02d", left / 60, left % 60)
                                         : "Code expired. Tap Add Another Parent for a new one.")
                                        .font(.system(.footnote, weight: .semibold))
                                        .foregroundStyle(left > 0 ? ParentTheme.body : ParentTheme.red)
                                        .monospacedDigit()
                                }
                                Text("On the other parent phone, open Netlock Parent, tap Join a Family, and type this code.")
                                    .font(.system(.footnote, weight: .semibold))
                                    .foregroundStyle(ParentTheme.body)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Button {
                            Task {
                                inviteWorking = true
                                invite = await model.createInvite()
                                inviteWorking = false
                            }
                        } label: {
                            Text(invite == nil ? (inviteWorking ? "Making a code…" : "Add Another Parent") : "Get a New Code")
                        }
                        .buttonStyle(ParentGlassButtonStyle(prominent: false))
                        .disabled(inviteWorking)

                        Divider()

                        Button {
                            showResetParents = true
                        } label: {
                            ParentCardRow(
                                symbol: "person.2.slash",
                                tint: ParentTheme.orange,
                                title: "Reset Other Parent Links",
                                value: "This phone stays linked",
                                valueTint: ParentTheme.body,
                                showsChevron: false
                            )
                        }
                        .buttonStyle(ParentPressableStyle())
                        .tint(.primary)

                        Divider()

                        Button(role: .destructive) {
                            showDisconnect = true
                        } label: {
                            ParentCardRow(
                                symbol: "iphone.slash",
                                tint: ParentTheme.red,
                                title: "Disconnect This Parent Phone",
                                valueTint: ParentTheme.red,
                                showsChevron: false
                            )
                        }
                        .buttonStyle(ParentPressableStyle())
                        .tint(ParentTheme.red)
                    }
                }

                // MARK: Extra children
                if model.isPaired {
                    ParentCardGroup(
                        title: "Extra children",
                        footer: "An extra-child code adds places to this family for new children. It works once. It is not an owner password."
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("Child places")
                                    .font(.system(.callout, weight: .bold))
                                    .foregroundStyle(ParentTheme.ink)
                                Spacer(minLength: 8)
                                Text("\(model.childCount) of \(model.maxChildren)")
                                    .font(.system(.subheadline, weight: .bold))
                                    .foregroundStyle(model.childCount >= model.maxChildren ? ParentTheme.orange : ParentTheme.accent)
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                            }
                            GeometryReader { proxy in
                                let fraction = model.maxChildren > 0
                                    ? min(1, Double(model.childCount) / Double(model.maxChildren))
                                    : 0
                                ZStack(alignment: .leading) {
                                    Capsule().fill(ParentTheme.track)
                                    Capsule()
                                        .fill(model.childCount >= model.maxChildren ? ParentTheme.orange : ParentTheme.accent)
                                        .frame(width: max(8, proxy.size.width * fraction))
                                        .animation(.spring(duration: 0.5, bounce: 0.15), value: model.childCount)
                                }
                            }
                            .frame(height: 8)
                            .accessibilityHidden(true)
                            Text("\(model.maxChildren - model.childCount) places left\(model.extraChildren > 0 ? " · \(model.extraChildren) extra" : "")")
                                .font(.system(.footnote, weight: .semibold))
                                .foregroundStyle(ParentTheme.body)
                        }
                        .animation(.snappy, value: model.maxChildren)

                        Divider()

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Redeem a code")
                                .font(.system(.footnote, weight: .bold))
                                .foregroundStyle(ParentTheme.body)
                            HStack(spacing: 12) {
                                ParentSymbolTile(symbol: "ticket.fill", tint: ParentTheme.accent)
                                TextField("XXXX-XXXX-XXXX-XXXX", text: $redeemCode)
                                    .font(.system(.callout, design: .monospaced, weight: .bold))
                                    .foregroundStyle(ParentTheme.ink)
                                    .textInputAutocapitalization(.characters)
                                    .autocorrectionDisabled()
                                    .submitLabel(.done)
                                    .onChange(of: redeemCode) { _, value in
                                        let cleaned = value.uppercased().filter { $0.isLetter || $0.isNumber }
                                        let trimmed = String(cleaned.prefix(16))
                                        if trimmed != value { redeemCode = trimmed }
                                    }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                ParentTheme.track.opacity(0.6),
                                in: RoundedRectangle(cornerRadius: ParentTheme.cornerSmall, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: ParentTheme.cornerSmall, style: .continuous)
                                    .strokeBorder(ParentTheme.accent.opacity(redeemCode.count == 16 ? 0.55 : 0), lineWidth: 1.5)
                            )
                            .animation(.snappy, value: redeemCode.count)

                            Button {
                                guard !redeemWorking else { return }
                                redeemWorking = true
                                redeemError = nil
                                redeemSuccess = nil
                                Task {
                                    let result = await model.redeemCode(redeemCode)
                                    redeemWorking = false
                                    if result.ok {
                                        redeemCode = ""
                                        let places = result.added == 1
                                            ? "1 extra child place"
                                            : "\(result.added) extra child places"
                                        redeemSuccess = "Added \(places). This family can now link up to \(model.maxChildren) children."
                                        await model.refresh(silent: true)
                                    } else if let error = result.error {
                                        redeemError = error
                                    }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    if redeemWorking {
                                        ProgressView()
                                            .controlSize(.small)
                                            .tint(.white)
                                    } else {
                                        Image(systemName: "ticket.fill")
                                    }
                                    Text(redeemWorking ? "Redeeming…" : "Redeem Code")
                                }
                            }
                            .buttonStyle(ParentGlassButtonStyle())
                            .disabled(redeemWorking || redeemCode.count != 16)
                        }

                        if let redeemError {
                            HStack(alignment: .top, spacing: 10) {
                                ParentSymbolTile(symbol: "exclamationmark.triangle.fill", tint: ParentTheme.red)
                                Text(redeemError)
                                    .font(.system(.footnote, weight: .semibold))
                                    .foregroundStyle(ParentTheme.red)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if let redeemSuccess {
                            HStack(alignment: .top, spacing: 10) {
                                ParentSymbolTile(symbol: "checkmark.circle.fill", tint: ParentTheme.accent)
                                Text(redeemSuccess)
                                    .font(.system(.footnote, weight: .semibold))
                                    .foregroundStyle(ParentTheme.accent)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                // MARK: App mode
                ParentCardGroup(
                    title: "App mode",
                    footer: "Switch to Child mode to use the filter and child screens. Protection, links, PIN and saved settings stay as they are. You can switch back from the child Settings screen."
                ) {
                    Button {
                        didCompleteParentOnboarding = true
                        appMode = AppMode.child
                    } label: {
                        ParentCardRow(
                            symbol: "arrow.left.arrow.right",
                            title: "Switch to Child Mode",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(ParentPressableStyle())
                    .tint(.primary)
                }

                // MARK: Server
                ParentCardGroup(
                    title: "Server",
                    footer: "Both apps use the same server. Each family can only read and change its own children."
                ) {
                    ParentStatusRow(
                        symbol: "server.rack",
                        title: "Server",
                        value: model.isOffline ? "Offline — last data" : "Connected",
                        isOn: !model.isOffline
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { ownerTap() }
                }

                ParentCardGroup(title: "What the server stores") {
                    Text("The server stores the link between parent phones and each child phone, the settings parents change, site requests, a short list of child events, the child's installed app list, push tokens, and the small status each child phone reports (filter on or off, counts, last seen). It never stores browsing history or the pages a child opens. Unlinking a child or deleting the family removes it.")
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(ParentTheme.body)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // MARK: Reset this phone
                ParentCardGroup(
                    title: "Reset this phone",
                    footer: "Removes Netlock data on this phone only: the filter, PIN, links, mode choice and saved settings. Family data and linked children on the server stay as they are."
                ) {
                    Button(role: .destructive) {
                        guard !resetWorking else { return }
                        if PINStore.shared.isSet {
                            resetPINRequest = PINRequest(
                                title: "Enter your parent PIN to reset this phone."
                            ) {
                                try? await Task.sleep(for: .milliseconds(350))
                                showResetConfirm = true
                            }
                        } else {
                            showResetConfirm = true
                        }
                    } label: {
                        ParentCardRow(
                            symbol: "arrow.counterclockwise",
                            tint: ParentTheme.red,
                            title: resetWorking ? "Resetting…" : "Reset This Phone",
                            valueTint: ParentTheme.red,
                            showsChevron: false
                        )
                    }
                    .buttonStyle(ParentPressableStyle())
                    .tint(ParentTheme.red)
                    .disabled(resetWorking)
                }

                // MARK: Delete family data
                if model.isPaired {
                    ParentCardGroup(
                        title: "Family data",
                        footer: "This removes every child and parent link and all stored settings from the server. Each child phone keeps filtering with the settings it already has."
                    ) {
                        Button(role: .destructive) {
                            showDeleteFamily = true
                        } label: {
                            ParentCardRow(
                                symbol: "trash",
                                tint: ParentTheme.red,
                                title: "Delete Family Data",
                                valueTint: ParentTheme.red,
                                showsChevron: false
                            )
                        }
                        .buttonStyle(ParentPressableStyle())
                        .tint(ParentTheme.red)
                    }
                }
            }
            .refreshable { await model.refresh() }
            .task { await refreshAuthStatus() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await refreshAuthStatus() }
                }
            }
            .pinGate($resetPINRequest)
            .sheet(isPresented: $showOwner) {
                ParentOwnerView(workerURL: model.workerURL)
                    .presentationDetents([.large])
            }
            .confirmationDialog(
                "Reset other parent links?",
                isPresented: $showResetParents,
                titleVisibility: .visible
            ) {
                Button("Reset Other Parent Links", role: .destructive) {
                    Task {
                        if await model.resetOtherParents() {
                            invite = nil
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes every other parent phone from the family. This phone stays linked. Other parent phones must join again with a new invite code.")
            }
            .confirmationDialog(
                "Turn off protection on this phone?",
                isPresented: $showDisableProtection,
                titleVisibility: .visible
            ) {
                Button("Turn Off Protection", role: .destructive) {
                    Task {
                        await protection.setAdultFilter(false)
                        protection.setSkinFilter(false)
                        await protection.setFilterVPN(false)
                        protectThisPhone = false
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The filter, adult filter and Safari extensions on this phone stop. Your parent dashboard and child links stay as they are.")
            }
            .confirmationDialog(
                "Disconnect this parent phone?",
                isPresented: $showDisconnect,
                titleVisibility: .visible
            ) {
                Button("Disconnect", role: .destructive) {
                    Task { await model.disconnectAndRevoke() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This ends the parent link for this phone on the server and forgets the token here. Children stay linked to any other parent phone in the family.")
            }
            .confirmationDialog(
                "Reset this phone?",
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button("Reset This Phone", role: .destructive) {
                    resetWorking = true
                    Task {
                        await LocalReset.run(model: protection, parent: model)
                        resetWorking = false
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes all Netlock data on this phone: the filter and VPN, PIN, parent link, child link, app mode and saved settings. Family data and child phones on the server are not deleted. This cannot be undone.")
            }
            .confirmationDialog(
                "Delete all family data on the server?",
                isPresented: $showDeleteFamily,
                titleVisibility: .visible
            ) {
                Button("Delete Family Data", role: .destructive) {
                    Task { _ = await model.deleteFamily() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Every child phone stops syncing and every parent phone in this family is signed out. Child phones keep filtering with the settings they already have. This cannot be undone.")
            }
        }
    }

    /// The owner screen stays out of sight: tap the Server row seven times to
    /// open it. The count resets after a short pause between taps.
    private func ownerTap() {
        let now = Date()
        ownerTapCount = now.timeIntervalSince(lastOwnerTap) > 1.5 ? 1 : ownerTapCount + 1
        lastOwnerTap = now
        if ownerTapCount >= 7 {
            ownerTapCount = 0
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            showOwner = true
        }
    }

    private func spacedCode(_ code: String) -> String {
        code.map(String.init).joined(separator: " ")
    }

    private func alertBinding(_ kinds: [String]) -> Binding<Bool> {
        Binding(
            get: { kinds.allSatisfy { model.alertFilters.allows($0) } },
            set: { value in
                var next = model.alertFilters
                for kind in kinds {
                    next.set(kind, value)
                }
                Task { await model.saveAlertFilters(next) }
            }
        )
    }

    private func refreshAuthStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authStatus = settings.authorizationStatus
    }
}
