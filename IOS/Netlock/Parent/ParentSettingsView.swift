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
    @State private var showOwnProtection = false
    @State private var showDisableProtection = false
    @State private var showResetConfirm = false
    @State private var resetPINRequest: PINRequest?
    @State private var resetWorking = false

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
                ParentCardGroup(
                    title: "Notifications",
                    footer: "iOS asks for permission the first time the app opens. You can change it later in the Settings app."
                ) {
                    ParentNoticeCard(
                        symbol: "bell.badge.fill",
                        tint: ParentTheme.accent,
                        title: "Child alerts",
                        message: "This phone sends a notification when a child phone changes a setting, enters a wrong PIN, loses protection, or asks for a site. Push arrives at once when the family server has push keys; otherwise the app checks on open and on background refresh."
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

                ParentCardGroup(
                    title: "Server",
                    footer: "Both apps use the same family server. Each family can only read and change its own children."
                ) {
                    ParentStatusRow(
                        symbol: "server.rack",
                        title: "Family server",
                        value: model.isOffline ? "Offline — last data" : "Connected",
                        isOn: !model.isOffline
                    )
                }

                if model.isPaired {
                    ParentCardGroup(
                        title: "Second parent",
                        footer: "An invite code links another parent phone to this same family. The code works once and expires after 10 minutes."
                    ) {
                        if let invite {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(spacedCode(invite.code))
                                    .font(.system(size: 30, weight: .bold, design: .monospaced))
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
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(left > 0 ? ParentTheme.body : ParentTheme.red)
                                        .monospacedDigit()
                                }
                                Text("On the other parent phone, open Netlock Parent, tap Join a Family, and type this code.")
                                    .font(.system(size: 13, weight: .semibold))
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
                    }

                    ParentCardGroup(title: "This parent phone") {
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

                ParentCardGroup(
                    title: "This phone",
                    footer: "Protection on this phone stays on this phone and is guarded by your PIN. When it is on, a Protection tab appears in the tab bar."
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
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(ParentTheme.ink)
                            Text(protectThisPhone ? (didCompleteOwnSetup ? "Filter on this phone is on" : "Finish setup to turn filtering on") : "Off")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(ParentTheme.body)
                        }
                    }
                    .tint(ParentTheme.accent)
                    if protectThisPhone {
                        Divider()
                        Button {
                            showOwnProtection = true
                        } label: {
                            ParentCardRow(
                                symbol: "shield.lefthalf.filled",
                                title: didCompleteOwnSetup ? "Open This Phone Protection" : "Set Up Protection on This Phone",
                                value: didCompleteOwnSetup ? nil : "Required",
                                valueTint: ParentTheme.orange,
                                showsChevron: didCompleteOwnSetup
                            )
                        }
                        .buttonStyle(ParentPressableStyle())
                        .tint(.primary)
                    }
                }

                ParentCardGroup(title: "What the server stores") {
                    Text("The family server stores the link between parent phones and each child phone, the settings parents change, site requests, a short list of child events, the child's installed app list, push tokens, and the small status each child phone reports (filter on or off, counts, last seen). It never stores browsing history or the pages a child opens. Unlinking a child or deleting the family removes it.")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ParentTheme.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .refreshable { await model.refresh() }
            .task { await refreshAuthStatus() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await refreshAuthStatus() }
                }
            }
            .fullScreenCover(isPresented: $showOwnProtection) {
                RootView()
            }
            .pinGate($resetPINRequest)
            .onChange(of: protectThisPhone) { _, on in
                if on && !didCompleteOwnSetup {
                    showOwnProtection = true
                }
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

    private func refreshAuthStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authStatus = settings.authorizationStatus
    }
}
