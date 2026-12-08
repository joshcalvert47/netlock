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
        TabView(selection: $tab) {
            HomeView(openTab: { tab = $0 })
                .tabItem { Label("Protection", systemImage: "shield.lefthalf.filled") }
                .tag(AppTab.protection)
            ScreenTimeView()
                .tabItem { Label("Screen Time", systemImage: "hourglass") }
                .tag(AppTab.screenTime)
            DNSView()
                .tabItem { Label("DNS", systemImage: "network") }
                .tag(AppTab.dns)
            SafariView()
                .tabItem { Label("Safari", systemImage: "safari") }
                .tag(AppTab.safari)
        }
        .task {
            await model.refresh()
            if !didCompleteOnboarding {
                showOnboarding = true
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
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
}
