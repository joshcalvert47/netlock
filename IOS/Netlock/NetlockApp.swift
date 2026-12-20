import SwiftUI
import UIKit

@main
struct NetlockApp: App {
    @UIApplicationDelegateAdaptor(FamilyPush.self) private var pushDelegate
    @State private var model: ProtectionModel

    init() {
        let model = ProtectionModel()
        _model = State(initialValue: model)
        // Registration has to happen before launch finishes for iOS to deliver
        // the background refresh at all.
        MainActor.assumeIsolated {
            BackgroundRefresh.register(model)
            FamilyPush.shared.setup()
            FamilyLinkController.shared.attach(model)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}
