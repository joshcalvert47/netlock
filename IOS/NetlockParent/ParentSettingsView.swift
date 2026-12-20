import SwiftUI
import UIKit
import UserNotifications

struct ParentSettingsView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var showDisconnect = false
    @State private var showDeleteFamily = false
    @State private var invite: ParentInvite?
    @State private var inviteWorking = false
    @State private var authStatus: UNAuthorizationStatus = .notDetermined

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
            ScreenScaffold(
                symbol: "gearshape.fill",
                title: "Settings",
                subtitle: model.isPaired ? "Parent phone linked" : "No parent link yet",
                isRefreshing: model.isRefreshing,
                onRefresh: { Task { await model.refresh() } }
            ) {
                CardGroup(
                    title: "Notifications",
                    footer: "iOS asks for permission the first time the app opens. You can change it later in the Settings app."
                ) {
                    NoticeCard(
                        symbol: "bell.badge.fill",
                        tint: Theme.accent,
                        title: "Child alerts",
                        message: "This phone sends a notification when a child phone changes a setting, enters a wrong PIN, loses protection, or asks for a site. Push arrives at once when the family server has push keys; otherwise the app checks on open and on background refresh."
                    )
                    Divider()
                    StatusRow(
                        symbol: "bell.fill",
                        title: "Permission",
                        value: authText,
                        isOn: authIsOn
                    )
                    Divider()
                    StatusRow(
                        symbol: "antenna.radiowaves.left.and.right",
                        title: "Push",
                        value: model.pushRegistered ? "On" : "Polling fallback",
                        isOn: model.pushRegistered
                    )
                    Divider()
                    Button {
                        openURL(URL(string: UIApplication.openSettingsURLString)!)
                    } label: {
                        CardRow(
                            symbol: "gearshape",
                            title: "Open Notification Settings"
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)
                    Divider()
                    Button {
                        ParentNotifier.requestAuthorization()
                        Task { await refreshAuthStatus() }
                    } label: {
                        CardRow(
                            symbol: "arrow.clockwise",
                            title: "Register for Push",
                            value: model.pushRegistered ? "On" : "Register",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)
                }

                CardGroup(
                    title: "Server",
                    footer: "Both apps use the same family server. Each family can only read and change its own children."
                ) {
                    StatusRow(
                        symbol: "server.rack",
                        title: "Family server",
                        value: model.isOffline ? "Offline — last data" : "Connected",
                        isOn: !model.isOffline
                    )
                }

                if model.isPaired {
                    CardGroup(
                        title: "Second parent",
                        footer: "An invite code links another parent phone to this same family. The code works once and expires after 10 minutes."
                    ) {
                        if let invite {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(spacedCode(invite.code))
                                    .font(.system(size: 30, weight: .bold, design: .monospaced))
                                    .foregroundStyle(Theme.accent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .textSelection(.enabled)
                                    .accessibilityLabel("Invite code \(invite.code.map(String.init).joined(separator: " "))")
                                TimelineView(.periodic(from: .now, by: 1)) { _ in
                                    let left = max(0, Int(invite.expiresAt.timeIntervalSinceNow.rounded(.up)))
                                    Text(left > 0
                                         ? String(format: "Code expires in %d:%02d", left / 60, left % 60)
                                         : "Code expired. Tap Add Another Parent for a new one.")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(left > 0 ? Theme.body : Theme.red)
                                        .monospacedDigit()
                                }
                                Text("On the other parent phone, open Netlock Parent, tap Join a Family, and type this code.")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.body)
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
                        .buttonStyle(GlassButtonStyle(prominent: false))
                        .disabled(inviteWorking)
                    }

                    CardGroup(title: "This parent phone") {
                        Button(role: .destructive) {
                            showDisconnect = true
                        } label: {
                            CardRow(
                                symbol: "iphone.slash",
                                tint: Theme.red,
                                title: "Disconnect This Parent Phone",
                                valueTint: Theme.red,
                                showsChevron: false
                            )
                        }
                        .buttonStyle(PressableStyle())
                        .tint(Theme.red)
                    }

                    CardGroup(
                        title: "Family data",
                        footer: "This removes every child and parent link and all stored settings from the server. Each child phone keeps filtering with the settings it already has."
                    ) {
                        Button(role: .destructive) {
                            showDeleteFamily = true
                        } label: {
                            CardRow(
                                symbol: "trash",
                                tint: Theme.red,
                                title: "Delete Family Data",
                                valueTint: Theme.red,
                                showsChevron: false
                            )
                        }
                        .buttonStyle(PressableStyle())
                        .tint(Theme.red)
                    }
                }

                CardGroup(title: "What the server stores") {
                    Text("The family server stores the link between parent phones and each child phone, the settings parents change, site requests, a short list of child events, the child's installed app list, push tokens, and the small status each child phone reports (filter on or off, counts, last seen). It never stores browsing history or the pages a child opens. Unlinking a child or deleting the family removes it.")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.body)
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
