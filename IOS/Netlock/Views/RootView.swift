import SwiftUI

/// The tabs, so a row on the dashboard can jump straight to the screen that
/// controls it instead of leaving the parent to guess.
enum AppTab: Hashable {
    case protection
    /// The shield tab: the filter VPN that carries every app's lookups.
    case dns
    case blockers
    case settings
}

struct RootView: View {
    @Environment(ProtectionModel.self) private var model
    @AppStorage("didCompleteOnboarding") private var didCompleteOnboarding = false
    @AppStorage("protectThisPhone") private var protectThisPhone = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Set by the owner's test preview: shows the child tabs without opening
    /// onboarding over them.
    var previewMode: Bool = false
    @State private var showOnboarding = false
    @State private var tab: AppTab = .protection
    /// A screen is built the first time it is opened and then kept, so launch
    /// does one read instead of three and scroll positions survive a tab change.
    @State private var opened: Set<AppTab> = [.protection]

    /// True when the parent phone set "Only parent changes settings" on this
    /// linked child phone. Then this phone shows only the read-only summary.
    private var parentLocked: Bool {
        model.parentOnlySettings && model.family.linked
    }

    var body: some View {
        Group {
            if parentLocked {
                parentSummary
            } else {
                tabs
            }
        }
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
            if !didCompleteOnboarding, !previewMode {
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
                    page(.protection) { HomeView(openTab: { tab = $0 }, previewMode: previewMode) }
                }
                if opened.contains(.blockers) {
                    page(.blockers) { ScreenTimeView() }
                }
                if opened.contains(.settings) {
                    page(.settings) { SettingsView() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeInOut(duration: 0.22), value: tab)

            tabBar
        }
        .onChange(of: tab) { _, value in
            opened.insert(value)
        }
    }

    /// Shown on a linked child phone when the parent turned on "Only parent
    /// changes settings": no tabs and no controls, only the protection summary.
    private var parentSummary: some View {
        HomeView(openTab: { _ in }, parentLocked: true, previewMode: previewMode)
            .safeAreaInset(edge: .bottom) {
                Text("Only your parent phone can change these settings.")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(Theme.body)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background {
                        Theme.card
                            .overlay(alignment: .top) {
                                Rectangle()
                                    .fill(Theme.cardLine)
                                    .frame(height: 1)
                            }
                            .ignoresSafeArea(edges: .bottom)
                    }
            }
    }

    private func page<Content: View>(
        _ item: AppTab,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isCurrent = tab == item

        return content()
            .opacity(isCurrent ? 1 : 0)
            .offset(y: isCurrent || reduceMotion ? 0 : 8)
            .scaleEffect(isCurrent || reduceMotion ? 1 : 0.985, anchor: .top)
            .allowsHitTesting(isCurrent)
            .accessibilityHidden(!isCurrent)
    }

    // MARK: - Tab bar

    /// Edge to edge and stuck to the bottom: the same card face as the page, a
    /// single line on top, and the fill running behind the home indicator.
    private var tabBar: some View {
        HStack(spacing: 0) {
            tabButton(.protection, "Protection", filled: "shield.lefthalf.filled", outline: "shield")
            tabButton(.dns, "Shield", filled: "lock.shield.fill", outline: "lock.shield")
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
                    .font(.system(.body, weight: .semibold))
                    .frame(height: 20)
                Text(title)
                    .font(.system(.caption2, weight: .bold))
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
