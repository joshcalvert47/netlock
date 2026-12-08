import SwiftUI

@main
struct NetlockApp: App {
    @State private var model = ProtectionModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}
