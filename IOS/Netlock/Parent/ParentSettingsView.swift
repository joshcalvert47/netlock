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
    @State private var showAdminLogin = false
    @State private var adminAlertTitle = "Admin login"
    @State private var adminPassword = ""
    @State private var adminLimitText = ""
    @State private var showAdminLock = false
    @State private var showResetParents = false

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

                // MARK: Admin access
                if model.isPaired {
                    ParentCardGroup(
                        title: "Admin access",
                        footer: adminFooter
                    ) {
                        ParentStatusRow(
                            symbol: "key.fill",
                            title: "Admin access",
                            value: model.adminUnlocked ? "On" : "Off",
                            isOn: model.adminUnlocked
                        )
                        if model.adminUnlocked {
                            Divider()
                            ParentStatusRow(
                                symbol: "person.3.fill",
                                title: "Child limit",
                                value: adminLimitDescription
                            )
                            Divider()
                            Button {
                                adminPassword = ""
                                adminLimitText = model.adminChildLimit.map(String.init) ?? ""
                                adminAlertTitle = "Change child limit"
                                showAdminLogin = true
                            } label: {
                                ParentCardRow(
                                    symbol: "slider.horizontal.3",
                                    title: "Change Limit",
                                    showsChevron: false
                                )
                            }
                            .buttonStyle(ParentPressableStyle())
                            .tint(.primary)
                            Divider()
                            Button(role: .destructive) {
                                showAdminLock = true
                            } label: {
                                ParentCardRow(
                                    symbol: "lock.fill",
                                    tint: ParentTheme.red,
                                    title: "Turn Off Admin Access",
                                    valueTint: ParentTheme.red,
                                    showsChevron: false
                                )
                            }
                            .buttonStyle(ParentPressableStyle())
                            .tint(ParentTheme.red)
                            if !model.adminLog.isEmpty {
                                Divider()
                                Text("Recent admin activity")
                                    .font(.system(.caption, weight: .bold))
                                    .foregroundStyle(ParentTheme.body)
                                ForEach(Array(model.adminLog.prefix(3))) { entry in
                                    HStack(alignment: .top, spacing: 10) {
                                        ParentSymbolTile(symbol: "clock.arrow.circlepath", tint: .secondary)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.text)
                                                .font(.system(.footnote, weight: .semibold))
                                                .foregroundStyle(ParentTheme.ink)
                                            Text(entry.dateText)
                                                .font(.system(.caption2, weight: .semibold))
                                                .foregroundStyle(ParentTheme.body)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                }
                            }
                        } else {
                            Divider()
                            Button {
                                adminPassword = ""
                                adminLimitText = ""
                                adminAlertTitle = "Admin login"
                                showAdminLogin = true
                            } label: {
                                ParentCardRow(
                                    symbol: "lock.open.fill",
                                    title: "Admin Login",
                                    showsChevron: false
                                )
                            }
                            .buttonStyle(ParentPressableStyle())
                            .tint(.primary)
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
            .alert(adminAlertTitle, isPresented: $showAdminLogin) {
                SecureField("Admin password", text: $adminPassword)
                TextField("Child limit (blank = unlimited)", text: $adminLimitText)
                    .keyboardType(.numberPad)
                Button("Unlock", action: submitAdminLogin)
                Button("Cancel", role: .cancel) {
                    adminPassword = ""
                    adminLimitText = ""
                }
            } message: {
                Text("Enter the admin password. Add a child limit from 1 to 100, or leave it blank for unlimited children.")
            }
            .confirmationDialog(
                "Turn off admin access?",
                isPresented: $showAdminLock,
                titleVisibility: .visible
            ) {
                Button("Turn Off Admin Access", role: .destructive) {
                    Task { _ = await model.lockAdmin() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The family limit goes back to 10 children. Children already linked stay linked.")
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

    private func spacedCode(_ code: String) -> String {
        code.map(String.init).joined(separator: " ")
    }

    private var adminLimitDescription: String {
        if let limit = model.adminChildLimit {
            return "\(limit) children"
        }
        return "Unlimited"
    }

    private var adminFooter: String {
        if model.adminUnlocked {
            if let limit = model.adminChildLimit {
                return "This family can add up to \(limit) children."
            }
            return "Unlimited children are on for this family."
        }
        return "Enter the admin password to allow unlimited children or set a custom child limit."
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

    private func submitAdminLogin() {
        let raw = adminLimitText.trimmingCharacters(in: .whitespacesAndNewlines)
        var limit: Int?
        if !raw.isEmpty {
            guard let value = Int(raw), (1...100).contains(value) else {
                adminPassword = ""
                adminLimitText = ""
                model.message = "Enter a child limit from 1 to 100, or leave it blank for unlimited."
                return
            }
            limit = value
        }
        let password = adminPassword
        adminPassword = ""
        adminLimitText = ""
        Task { _ = await model.unlockAdmin(password: password, childLimit: limit) }
    }

    private func refreshAuthStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authStatus = settings.authorizationStatus
    }
}
