import SwiftUI
import UIKit
import UserNotifications

/// Which mode this phone is set up for. Stored so the app opens straight to it.
enum AppMode {
    static let child = "child"
    static let parent = "parent"
}

/// First screen on a new install: one app, two modes.
struct ModeChoiceView: View {
    @Environment(ProtectionModel.self) private var protection
    @Environment(ParentModel.self) private var parent
    @AppStorage("appMode") private var appMode = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    ParentSymbolTile(symbol: "shield.lefthalf.filled", tint: ParentTheme.accent)
                    Text("Netlock")
                        .font(.system(.largeTitle, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)
                }
                .padding(.top, 24)

                Text("Choose how you use this phone. This phone stays in the mode you pick. To change it later, reset the app.")
                    .font(.system(.callout, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)

                ParentCard {
                    HStack(spacing: 12) {
                        ParentSymbolTile(symbol: "iphone", tint: ParentTheme.accent)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Child phone")
                                .font(.system(.title3, weight: .bold))
                                .foregroundStyle(ParentTheme.ink)
                            Text("Filter this phone. Set a parent PIN. Link to a parent phone if you want one to manage it.")
                                .font(.system(.footnote, weight: .semibold))
                                .foregroundStyle(ParentTheme.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Button {
                        appMode = AppMode.child
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "iphone")
                            Text("Set up as Child")
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(ParentGlassButtonStyle(prominent: true))
                }

                ParentCard {
                    HStack(spacing: 12) {
                        ParentSymbolTile(symbol: "person.2.fill", tint: ParentTheme.accent)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Parent phone")
                                .font(.system(.title3, weight: .bold))
                                .foregroundStyle(ParentTheme.ink)
                            Text("See your children's phones, answer requests and change settings. You can also protect this phone with a PIN.")
                                .font(.system(.footnote, weight: .semibold))
                                .foregroundStyle(ParentTheme.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Button {
                        appMode = AppMode.parent
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "person.2.fill")
                            Text("Set up as Parent")
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(ParentGlassButtonStyle(prominent: false))
                }
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .parentThemeBackdrop()
    }
}

/// Posted by the owner screen to open a temporary child view for testing.
extension Notification.Name {
    static let netlockPreviewChild = Notification.Name("netlockPreviewChild")
}

/// The single app root. Opens the chosen mode and its onboarding.
struct UnifiedRootView: View {
    @Environment(ParentModel.self) private var parent
    @AppStorage("appMode") private var appMode = ""
    @AppStorage("didCompleteParentOnboarding") private var didCompleteParentOnboarding = false
    @State private var showChildPreview = false

    var body: some View {
        Group {
            switch appMode {
            case AppMode.child:
                RootView()
            case AppMode.parent:
                if !parent.isSignedIn {
                    ParentSignInGateView()
                } else if didCompleteParentOnboarding {
                    ParentRootView()
                } else {
                    ParentOnboardingView()
                }
            default:
                ModeChoiceView()
            }
        }
        .fullScreenCover(isPresented: $showChildPreview) {
            ChildPreviewView()
        }
        .onReceive(NotificationCenter.default.publisher(for: .netlockPreviewChild)) { _ in
            showChildPreview = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .netlockLocalReset)) { _ in
            appMode = ""
            didCompleteParentOnboarding = false
            showChildPreview = false
        }
    }
}

/// The first screen of parent mode when no parent account is signed in. The
/// parent app cannot be used until an email account is signed in.
struct ParentSignInGateView: View {
    @State private var showSignIn = false
    @State private var showCreateAccount = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    ParentSymbolTile(symbol: "person.2.fill", tint: ParentTheme.accent)
                    Text("Netlock")
                        .font(.system(.largeTitle, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)
                }
                .padding(.top, 24)

                ParentCard {
                    Text("Sign in with your parent account to use the parent mode.")
                        .font(.system(.callout, weight: .semibold))
                        .foregroundStyle(ParentTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("The same email and password works on every parent phone in this family and shows every linked child.")
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(ParentTheme.body)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        showSignIn = true
                    } label: {
                        Text("Sign In")
                    }
                    .buttonStyle(ParentGlassButtonStyle(prominent: true))

                    Button {
                        showCreateAccount = true
                    } label: {
                        Text("Create Account")
                    }
                    .buttonStyle(ParentGlassButtonStyle(prominent: false))
                }
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .parentThemeBackdrop()
        .sheet(isPresented: $showSignIn) {
            SignInView()
        }
        .sheet(isPresented: $showCreateAccount) {
            CreateAccountView()
        }
    }
}

/// Owner-only test view: shows the child screens without changing this phone's
/// mode. The top bar stays visible so the owner can go back at any time.
struct ChildPreviewView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "eye.fill")
                    .font(.system(.footnote, weight: .bold))
                    .foregroundStyle(ParentTheme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Child view · test")
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)
                    Text("Changes here apply to this phone.")
                        .font(.system(.caption2, weight: .semibold))
                        .foregroundStyle(ParentTheme.body)
                }
                Spacer(minLength: 8)
                Button {
                    dismiss()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left")
                        Text("Back to Parent")
                    }
                    .font(.system(.subheadline, weight: .bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(ParentTheme.accent, in: Capsule())
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(ParentTheme.card)

            Rectangle()
                .fill(ParentTheme.track)
                .frame(height: 1)

            RootView(previewMode: true)
        }
        .background(ParentTheme.card.ignoresSafeArea())
    }
}

/// Short parent setup: notifications, optional own-phone protection, optional add child.
struct ParentOnboardingView: View {
    @Environment(ParentModel.self) private var parent
    @Environment(ProtectionModel.self) private var protection
    @AppStorage("didCompleteParentOnboarding") private var didCompleteParentOnboarding = false
    @AppStorage("protectThisPhone") private var protectThisPhone = false
    @AppStorage("didCompleteOnboarding") private var didCompleteOwnSetup = false
    @State private var showAddChild = false
    @State private var showOwnSetup = false
    @State private var authStatus: UNAuthorizationStatus = .notDetermined

    private var authText: String {
        switch authStatus {
        case .authorized: return "Allowed"
        case .provisional: return "Quiet"
        case .ephemeral: return "Temporary"
        case .denied: return "Denied in Settings"
        case .notDetermined: return "Not asked yet"
        @unknown default: return "Unknown"
        }
    }

    private var ownSetupDone: Bool {
        !protectThisPhone || didCompleteOwnSetup
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    ParentSymbolTile(symbol: "person.2.fill", tint: ParentTheme.accent)
                    Text("Parent setup")
                        .font(.system(.title, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)
                }
                .padding(.top, 24)

                ParentCardGroup(title: "1. Notifications") {
                    ParentStatusRow(
                        symbol: "bell.fill",
                        title: "Permission",
                        value: authText,
                        isOn: authStatus == .authorized || authStatus == .provisional || authStatus == .ephemeral
                    )
                    Button {
                        ParentNotifier.requestAuthorization()
                        Task {
                            try? await Task.sleep(for: .seconds(1))
                            await refreshAuth()
                        }
                    } label: {
                        Text("Allow Notifications")
                    }
                    .buttonStyle(ParentGlassButtonStyle(prominent: false))
                }

                ParentCardGroup(
                    title: "2. Protect this phone too (optional)",
                    footer: "Runs the same filter on this phone as on a child phone. You set a parent PIN to change it. It stays on this phone and is not controlled by another parent."
                ) {
                    Toggle(isOn: $protectThisPhone) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Protect this phone")
                                .font(.system(.callout, weight: .bold))
                                .foregroundStyle(ParentTheme.ink)
                            Text(protectThisPhone ? "Tap below to allow permissions, choose filters and set a PIN." : "Off")
                                .font(.system(.caption, weight: .semibold))
                                .foregroundStyle(ParentTheme.body)
                        }
                    }
                    .tint(ParentTheme.accent)

                    if protectThisPhone && !didCompleteOwnSetup {
                        Button {
                            showOwnSetup = true
                        } label: {
                            Text("Set Up Protection on This Phone")
                        }
                        .buttonStyle(ParentGlassButtonStyle(prominent: true))
                    } else if protectThisPhone && didCompleteOwnSetup {
                        Label("Protection is set up on this phone", systemImage: "checkmark.circle.fill")
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(ParentTheme.accent)
                    }
                }

                ParentCardGroup(
                    title: "3. Add a child (optional)",
                    footer: "Type the 8-character code from the child phone. You can add more children later from the Children tab."
                ) {
                    if parent.children.isEmpty {
                        Text("No children linked yet.")
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(ParentTheme.body)
                    } else {
                        Text("\(parent.children.count) linked")
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(ParentTheme.accent)
                    }
                    Button {
                        showAddChild = true
                    } label: {
                        Text("Add a Child")
                    }
                    .buttonStyle(ParentGlassButtonStyle(prominent: false))
                }

                Button {
                    guard ownSetupDone else {
                        showOwnSetup = true
                        return
                    }
                    didCompleteParentOnboarding = true
                } label: {
                    Text(ownSetupDone ? "Finish" : "Finish Protection Setup First")
                }
                .buttonStyle(ParentGlassButtonStyle(prominent: ownSetupDone))
                .disabled(!ownSetupDone)
                .opacity(ownSetupDone ? 1 : 0.55)

                Button("Skip for now") {
                    didCompleteParentOnboarding = true
                }
                .font(.system(.subheadline, weight: .semibold))
                .frame(maxWidth: .infinity)
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .parentThemeBackdrop()
        .sheet(isPresented: $showAddChild) {
            AddChildView()
        }
        .fullScreenCover(isPresented: $showOwnSetup) {
            OnboardingView(forOwnDevice: true)
        }
        .task { await refreshAuth()
            await parent.refresh(silent: true)
        }
        .onChange(of: protectThisPhone) { _, on in
            if on && !didCompleteOwnSetup {
                showOwnSetup = true
            }
        }
        .onChange(of: didCompleteOwnSetup) { _, done in
            if done { protectThisPhone = true }
        }
    }

    private func refreshAuth() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authStatus = settings.authorizationStatus
        await parent.refresh(silent: true)
    }
}
