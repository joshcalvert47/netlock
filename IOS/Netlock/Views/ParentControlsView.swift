import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(ProtectionModel.self) private var model

    @State private var showSetup = false
    @State private var showChange = false
    @State private var showOnboarding = false
    @State private var showFamilyLink = false
    @State private var pinRequest: PINRequest?
    @State private var recoverySet = PINStore.shared.hasRecovery
    @State private var recoverySecret: String?
    @AppStorage("appMode") private var appMode = AppMode.child
    @AppStorage("didCompleteParentOnboarding") private var didCompleteParentOnboarding = false
    @AppStorage("protectThisPhone") private var protectThisPhone = false
    @State private var dailyGoalMinutes = NetlockShared.dailyGoalMinutes

    var body: some View {
        ScreenScaffold(
            symbol: "gearshape.fill",
            title: "Settings",
            subtitle: model.pinSet ? "Parent PIN set" : "Parent PIN not set"
        ) {
            CardGroup(title: "Parent PIN") {
                if model.pinSet {
                    StatusRow(
                        symbol: "person.badge.key",
                        title: "Parent PIN",
                        value: "On",
                        isOn: true
                    )

                    Divider()

                    Button {
                        showChange = true
                    } label: {
                        CardRow(
                            symbol: "key",
                            title: "Change PIN",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)

                    Divider()

                    Button(role: .destructive) {
                        pinRequest = PINRequest(
                            title: "Enter your parent PIN to turn the PIN off."
                        ) {
                            PINStore.shared.remove()
                            PINStore.shared.clearRecovery()
                            recoverySet = false
                            recoverySecret = nil
                            await model.refresh()
                        }
                    } label: {
                        CardRow(
                            symbol: "key.slash",
                            tint: Theme.red,
                            title: "Turn off PIN",
                            valueTint: Theme.red,
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(Theme.red)
                } else {
                    Button {
                        showSetup = true
                    } label: {
                        CardRow(
                            symbol: "person.badge.key",
                            title: "Set a Parent PIN",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)
                }
            }

            CardGroup(title: "Authenticator recovery") {
                if recoverySet {
                    Button {
                        recoverySecret = PINStore.shared.recoverySecret
                    } label: {
                        CardRow(
                            symbol: "key.horizontal",
                            title: "Show secret",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)

                    Divider()

                    Button(role: .destructive) {
                        PINStore.shared.clearRecovery()
                        recoverySet = false
                        recoverySecret = nil
                    } label: {
                        CardRow(
                            symbol: "key.slash",
                            tint: Theme.red,
                            title: "Turn off recovery",
                            valueTint: Theme.red,
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(Theme.red)
                } else {
                    Button {
                        guard model.pinSet else {
                            model.message = "Set a parent PIN first."
                            return
                        }
                        let secret = Totp.newSecret()
                        PINStore.shared.enableRecovery(secret)
                        recoverySet = true
                        recoverySecret = secret
                    } label: {
                        CardRow(
                            symbol: "key.horizontal",
                            title: "Set up authenticator recovery",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)
                }
            }

            CardGroup(
                title: "Family link",
                footer: "A linked parent phone can change filters and sites on this phone. The filter keeps working when this phone is offline."
            ) {
                if model.family.linked {
                    StatusRow(
                        symbol: "person.2.fill",
                        title: "Linked to a parent",
                        value: model.family.parentName ?? "On",
                        isOn: true
                    )

                    Divider()

                    Button {
                        showFamilyLink = true
                    } label: {
                        CardRow(
                            symbol: "link",
                            title: "Family link details",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)

                    Divider()

                    Button(role: .destructive) {
                        let ask = {
                            Task {
                                await model.family.unlink()
                            }
                        }
                        guard model.pinSet else {
                            ask()
                            return
                        }
                        pinRequest = PINRequest(
                            title: "Enter your parent PIN to ask a parent to unlink this phone."
                        ) {
                            await model.family.unlink()
                        }
                    } label: {
                        CardRow(
                            symbol: "link.badge.plus",
                            tint: Theme.red,
                            title: "Ask Parent to Unlink",
                            valueTint: Theme.red,
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(Theme.red)
                } else if model.family.isConfigured {
                    Button {
                        showFamilyLink = true
                    } label: {
                        CardRow(
                            symbol: "link",
                            title: "Waiting for a parent",
                            value: model.family.codeCountdown,
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)
                } else {
                    Button {
                        showFamilyLink = true
                    } label: {
                        CardRow(
                            symbol: "link",
                            title: "Link to a Parent",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)
                }
            }

            CardGroup(title: "System settings") {
                CardRow(
                    symbol: "key.fill",
                    title: "Screen Time passcode",
                    value: model.screenTimePasscodeConfirmed ? "Confirmed" : "Not confirmed",
                    valueTint: model.screenTimePasscodeConfirmed ? Theme.accent : Theme.red,
                    showsChevron: false
                )

                Divider()

                SettingsPathRow(target: .screenTime)
            }

            CardGroup(
                title: "App mode",
                footer: "Switching keeps your protection, family link, PIN and settings. You can switch back from the parent Settings screen."
            ) {
                Button {
                    didCompleteParentOnboarding = true
                    appMode = AppMode.parent
                } label: {
                    CardRow(
                        symbol: "arrow.left.arrow.right",
                        title: appMode == AppMode.parent ? "This Phone's Protection" : "Switch to Parent Mode",
                        showsChevron: false
                    )
                }
                .buttonStyle(PressableStyle())
                .tint(.primary)
            }

            CardGroup(
                title: "Daily goal",
                footer: "Your goal is saved on this phone only. It does not change the parent's limits."
            ) {
                Stepper(
                    value: Binding(
                        get: { dailyGoalMinutes },
                        set: { value in
                            dailyGoalMinutes = min(max((value / 15) * 15, 15), 480)
                            NetlockShared.setDailyGoalMinutes(dailyGoalMinutes)
                        }
                    ),
                    in: 15...480,
                    step: 15
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Screen time goal")
                            .font(.system(.callout, weight: .bold))
                            .foregroundStyle(Theme.ink)
                        Text("\(dailyGoalMinutes) min a day")
                            .font(.system(.caption, weight: .semibold))
                            .foregroundStyle(Theme.body)
                    }
                }
            }

            CardGroup(title: "Setup") {
                Button {
                    showOnboarding = true
                } label: {
                    CardRow(
                        symbol: "checklist",
                        title: "Run Setup Again",
                        showsChevron: false
                    )
                }
                .buttonStyle(PressableStyle())
                .tint(.primary)
            }
        }
        .refreshable { await model.reload() }
        .sheet(isPresented: $showSetup) {
            PINSetupView(title: "Set Parent PIN") {
                Task { await model.refresh() }
            }
        }
        .sheet(isPresented: $showChange) {
            PINSetupView(title: "Change Parent PIN", requiresCurrent: true) {
                Task { await model.refresh() }
            }
        }
        .pinGate($pinRequest)
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView(forOwnDevice: protectThisPhone)
        }
        .sheet(isPresented: $showFamilyLink) {
            FamilyLinkSheet()
        }
        .sheet(item: Binding(
            get: { recoverySecret.map(RecoverySheet.init(secret:)) },
            set: { if $0 == nil { recoverySecret = nil } }
        )) { item in
            RecoverySecretView(secret: item.secret)
        }
        .task {
            recoverySet = PINStore.shared.hasRecovery
            await model.refresh()
        }
    }

}

private struct RecoverySheet: Identifiable {
    let id = UUID()
    let secret: String

    init(secret: String) {
        self.secret = secret
    }
}

/// Shows the authenticator secret once, with the code it produces now and the
/// link an authenticator app reads.
private struct RecoverySecretView: View {
    let secret: String

    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var now: Date { .now }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button("Done") { dismiss() }
                    .fontWeight(.semibold)
                Spacer(minLength: 0)
            }

            Text("Authenticator recovery")
                .font(.title2.bold())

            Text("Add this secret to Google Authenticator, Authy or another authenticator app. Keep that app somewhere safe. The secret is shown only here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text("SECRET")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
            Text(secret)
                .font(.system(.callout, design: .monospaced, weight: .semibold))
                .textSelection(.enabled)

            Text("LINK")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
            Text(Totp.uri(secret: secret))
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)

            Button {
                UIPasteboard.general.string = Totp.uri(secret: secret)
                copied = true
            } label: {
                Text(copied ? "Copied link" : "Copy link")
            }
            .buttonStyle(GlassButtonStyle(prominent: false))

            Spacer(minLength: 0)
        }
        .padding(20)
        .presentationDetents([.medium, .large])
    }
}
