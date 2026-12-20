import SwiftUI
import UIKit

@main
struct NetlockApp: App {
    @UIApplicationDelegateAdaptor(FamilyPush.self) private var pushDelegate
    @State private var model: ProtectionModel
    @State private var parentModel: ParentModel

    init() {
        let model = ProtectionModel()
        let parentModel = ParentModel()
        _model = State(initialValue: model)
        _parentModel = State(initialValue: parentModel)
        // Registration has to happen before launch finishes for iOS to deliver
        // the background refresh at all.
        MainActor.assumeIsolated {
            BackgroundRefresh.register(model)
            ParentBackgroundRefresh.register(parentModel)
            FamilyPush.shared.setup()
            ParentNotifier.setup()
            FamilyLinkController.shared.attach(model)
        }
    }

    var body: some Scene {
        WindowGroup {
            UnifiedRootView()
                .environment(model)
                .environment(parentModel)
        }
    }
}
