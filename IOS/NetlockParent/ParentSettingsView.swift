import SwiftUI

struct ParentSettingsView: View {
    @Environment(ParentModel.self) private var model

    @State private var showDisconnect = false

    var body: some View {
        NavigationStack {
            ScreenScaffold(
                symbol: "gearshape.fill",
                title: "Settings",
                subtitle: model.isPaired ? "Parent phone linked" : "No parent link yet",
                isRefreshing: model.isRefreshing,
                onRefresh: { Task { await model.refresh() } }
            ) {
                CardGroup(
                    title: "Notifications",
                    footer: "iOS asks for permission the first time the app opens. You can change it later in the Settings app."
                ) {
                    NoticeCard(
                        symbol: "bell.badge.fill",
                        tint: Theme.accent,
                        title: "Child alerts",
                        message: "This phone sends a notification when a child phone changes a setting, enters a wrong PIN, or loses protection."
                    )
                }

                CardGroup(
                    title: "Server",
                    footer: "Both apps use the same public family server. Each family can only read and change its own children."
                ) {
                    StatusRow(
                        symbol: "server.rack",
                        title: "Family server",
                        value: "Connected",
                        isOn: true
                    )

                    Divider()

                    Text("netlock.jcalv.workers.dev")
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.body)
                        .textSelection(.enabled)
                }

                if model.isPaired {
                    CardGroup(title: "This parent phone") {
                        Button(role: .destructive) {
                            showDisconnect = true
                        } label: {
                            CardRow(
                                symbol: "iphone.slash",
                                tint: Theme.red,
                                title: "Disconnect This Parent Phone",
                                valueTint: Theme.red,
                                showsChevron: false
                            )
                        }
                        .buttonStyle(PressableStyle())
                        .tint(Theme.red)
                    }
                }

                CardGroup(title: "What the server stores") {
                    Text("The family server stores the link between this phone and each child phone, the settings you change, a short list of child events, and the small status each child phone reports (filter on or off, counts, last seen). It never stores browsing history or the pages a child opens.")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .refreshable { await model.refresh() }
            .confirmationDialog(
                "Disconnect this parent phone?",
                isPresented: $showDisconnect,
                titleVisibility: .visible
            ) {
                Button("Disconnect", role: .destructive) {
                    model.disconnect()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This forgets the parent link on this phone. Children stay linked until you unlink them on the child phone or pair them again.")
            }
        }
    }
}
