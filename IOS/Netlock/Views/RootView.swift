import SwiftUI

/// The tabs, so a row on the dashboard can jump straight to the screen that
/// controls it instead of leaving the parent to guess.
enum AppTab: Hashable {
    case protection
    case screenTime
    case dns
    case safari
}

struct RootView: View {
    @Environment(ProtectionModel.self) private var model
    @AppStorage("didCompleteOnboarding") private var didCompleteOnboarding = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var showOnboarding = false
    @State private var tab: AppTab = .protection

    var body: some View {
        tabs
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
            // Windows for the DeviceActivity monitor: iOS re-applies the VPN
            // shields at each boundary even when the app is closed.
            ActivitySchedule.start()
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
            OnboardingView()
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

    /// Icons only: the labels are gone on every tab, and on iOS 26 the bar
    /// shrinks out of the way as soon as the page scrolls down.
    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 26.0, *) {
            tabView.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            tabView
        }
    }

    private var tabView: some View {
        TabView(selection: $tab) {
            HomeView(openTab: { tab = $0 })
                .tabItem {
                    Image(systemName: "shield.lefthalf.filled")
                        .accessibilityLabel("Protection")
                }
                .tag(AppTab.protection)
            ScreenTimeView()
                .tabItem {
                    Image(systemName: "hourglass")
                        .accessibilityLabel("Screen Time")
                }
                .tag(AppTab.screenTime)
            DNSView()
                .tabItem {
                    Image(systemName: "lock.shield.fill")
                        .accessibilityLabel("VPN")
                }
                .tag(AppTab.dns)
            SafariView()
                .tabItem {
                    Image(systemName: "safari")
                        .accessibilityLabel("Safari")
                }
                .tag(AppTab.safari)
        }
    }
}
