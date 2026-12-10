import SwiftUI

@main
struct NetlockApp: App {
    @State private var model: ProtectionModel

    init() {
        let model = ProtectionModel()
        _model = State(initialValue: model)
        // Registration has to happen before launch finishes for iOS to deliver
        // the background refresh at all.
        MainActor.assumeIsolated {
            BackgroundRefresh.register(model)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}
