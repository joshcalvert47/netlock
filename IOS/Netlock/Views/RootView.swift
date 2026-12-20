import SwiftUI

/// The tabs, so a row on the dashboard can jump straight to the screen that
/// controls it instead of leaving the parent to guess.
enum AppTab: Hashable {
    case protection
    case dns
    case blockers
    case settings
}

struct RootView: View {
    @Environment(ProtectionModel.self) private var model
    @AppStorage("didCompleteOnboarding") private var didCompleteOnboarding = false
    @AppStorage("protectThisPhone") private var protectThisPhone = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var showOnboarding = false
    @State private var tab: AppTab = .protection
    /// A screen is built the first time it is opened and then kept, so launch
    /// does one read instead of three and scroll positions survive a tab change.
    @State private var opened: Set<AppTab> = [.protection]
    /// A parent PIN entered on a locked phone unlocks settings until relaunch.
    @State private var settingsUnlockedByPin = false
    @State private var showLockChoice = false
    @State private var lockPinRequest: PINRequest?

    var body: some View {
        tabs
        .tint(Theme.accent)
        .overlay {
            // Either the access every lock depends on is gone, or protection was
            // set up and the filter VPN has stopped: both leave the tabs with
            // nothing truthful to show.
            if model.isScreenTimeRevoked {
                ScreenTimeRequiredView()
                    .transition(.opacity)
            } else if model.isProtectionDown {
                ProtectionDownView()
                    .transition(.opacity)
            }
        }
        .animation(
            .smooth(duration: 0.3),
            value: model.isProtectionDown || model.isScreenTimeRevoked
        )
        .task {
            await model.refresh()
            if !didCompleteOnboarding {
                showOnboarding = true
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else {
                if phase == .background { BackgroundRefresh.schedule() }
                return
            }
            Task { await model.refresh() }
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView(forOwnDevice: protectThisPhone)
        }
        .onChange(of: model.parentOnlySettings) { _, locked in
            if locked { showOnboarding = false }
            settingsUnlockedByPin = false
        }
        .pinGate($lockPinRequest)
        .confirmationDialog(
            "Settings are locked",
            isPresented: $showLockChoice,
            titleVisibility: .visible
        ) {
            if PINStore.shared.isSet {
                Button("Use PIN") {
                    lockPinRequest = PINRequest(title: "Enter your parent PIN to change settings.") {
                        settingsUnlockedByPin = true
                    }
                }
            }
            if model.family.linked {
                Button("Ask parent") { askParent() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.family.linked
                 ? "Only your parent phone can change settings."
                 : "Enter the parent PIN to change settings.")
        }
        .alert(
            "Netlock",
            // While setup is up it shows its own alert; raising one from this
            // view too dismisses the full-screen cover.
            isPresented: Binding(
                get: { model.message != nil && !showOnboarding },
                set: { if !$0 { model.dismissMessage() } }
            )
        ) {
            Button("OK", role: .cancel) { model.dismissMessage() }
        } message: {
            Text(model.message ?? "")
        }
    }

    /// No system bar: a flat bar sits on the bottom edge, so the tabs use the
    /// same face as every section on the page. No glass either — the controls
    /// inside the screens are the only glass in the app.
    ///
    /// The four screens stay in one stack instead of a `TabView`, and the bar is
    /// laid out below them in a `VStack` instead of with `safeAreaInset`. A
    /// `TabView` does not pass a bottom inset down to its pages, and the pages
    /// here wrap a `NavigationStack`, which does not always take an inset either.
    /// A plain `VStack` puts the bar in its own band, so no page can reach under
    /// it. Every screen stays alive, so scroll positions survive a tab change.
    private var tabs: some View {
        VStack(spacing: 0) {
            ZStack {
                if opened.contains(.dns) {
                    page(.dns) { DNSView() }
                }
                if opened.contains(.protection) {
                    page(.protection) { HomeView(openTab: { tab = $0 }) }
                }
                if opened.contains(.blockers) {
                    page(.blockers) { ScreenTimeView() }
                }
                if opened.contains(.settings) {
                    page(.settings) { SettingsView() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if model.parentOnlySettings && model.family.linked && tab != .protection && !settingsUnlockedByPin {
                    ParentOnlyOverlay { showLockChoice = true }
                }
            }

            tabBar
        }
        .onChange(of: tab) { _, value in
            opened.insert(value)
        }
    }

    private func page<Content: View>(
        _ item: AppTab,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isCurrent = tab == item

        return content()
            .opacity(isCurrent ? 1 : 0)
            .allowsHitTesting(isCurrent)
            .accessibilityHidden(!isCurrent)
    }

    // MARK: - Tab bar

    /// Edge to edge and stuck to the bottom: the same card face as the page, a
    /// single line on top, and the fill running behind the home indicator.
    private var tabBar: some View {
        HStack(spacing: 0) {
            tabButton(.protection, "Protection", filled: "shield.lefthalf.filled", outline: "shield")
            tabButton(.dns, "VPN", filled: "lock.shield.fill", outline: "lock.shield")
            tabButton(.blockers, "Blockers", filled: "hand.raised.fill", outline: "hand.raised")
            tabButton(.settings, "Settings", filled: "gearshape.fill", outline: "gearshape")
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background {
            Theme.card
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Theme.cardLine)
                        .frame(height: 1)
                }
                .ignoresSafeArea(edges: .bottom)
        }
        .sensoryFeedback(.selection, trigger: tab)
    }

    /// Asks the parent phone for a settings change. The parent app posts a
    /// local notification when it sees the request.
    private func askParent() {
        let detail: String
        switch tab {
        case .dns: detail = "Child wants to change VPN settings."
        case .blockers: detail = "Child wants to change Blockers settings."
        case .settings, .protection: detail = "Child wants to change settings."
        }
        FamilyLinkController.shared.report(
            kind: "request",
            detail: detail,
            change: FamilyLinkController.changeRequest(for: detail)
        )
        model.message = "Request sent to your parent."
    }

    /// The current tab wears the accent colour and the filled icon, the rest stay
    /// quiet, so the bar reads at a glance without a second highlight shape.
    private func tabButton(
        _ item: AppTab,
        _ title: String,
        filled: String,
        outline: String
    ) -> some View {
        let isSelected = tab == item

        return Button {
            guard tab != item else { return }
            opened.insert(item)
            tab = item
        } label: {
            VStack(spacing: 3) {
                Image(systemName: isSelected ? filled : outline)
                    .font(.system(size: 17, weight: .semibold))
                    .frame(height: 20)
                Text(title)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? Theme.accent : Theme.body)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .animation(.snappy(duration: 0.2), value: isSelected)
    }
}

/// Covers the settings screens when a parent phone locked them: the screens
/// stay visible but greyed out. A tap offers the PIN or asking the parent.
private struct ParentOnlyOverlay: View {
    let onTap: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.35)

            Text("Only your parent phone can change settings.")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.top, 16)
                .padding(.horizontal, 24)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Asks your parent or lets you enter the PIN")
    }
}
