import SwiftUI

struct ParentControlsView: View {
    @Environment(ProtectionModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var showSetup = false
    @State private var showChange = false
    @State private var showOnboarding = false
    @State private var pinRequest: PINRequest?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if model.pinSet {
                        LabeledContent("Status", value: "On")
                        Button("Change PIN") { showChange = true }
                        Button("Turn off PIN", role: .destructive) {
                            pinRequest = PINRequest(
                                title: "Enter your parent PIN to turn the PIN off."
                            ) {
                                PINStore.shared.remove()
                                await model.refresh()
                            }
                        }
                    } else {
                        Button("Set a Parent PIN") { showSetup = true }
                    }
                } header: {
                    Text("Parent PIN")
                } footer: {
                    Text("Required before protection can be turned off.")
                }

                Section {
                    LabeledContent(
                        "Screen Time passcode",
                        value: model.screenTimePasscodeConfirmed ? "Confirmed" : "Not confirmed"
                    )
                    SettingsPathRow(target: .screenTime)
                } header: {
                    Text("System settings")
                } footer: {
                    Text("Setup asks you to confirm the passcode is set. A passcode a parent set through iCloud Family Sharing counts. It is the only way to stop these settings being changed in the Settings app.")
                }

                Section {
                    Button("Run Setup Again") { showOnboarding = true }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showSetup) {
                PINSetupView(title: "Set Parent PIN") {
                    Task { await model.refresh() }
                }
            }
            .sheet(isPresented: $showChange) {
                PINSetupView(title: "Change Parent PIN", requiresCurrent: true) {
                    Task { await model.refresh() }
                }
            }
            .pinGate($pinRequest)
            .fullScreenCover(isPresented: $showOnboarding) {
                OnboardingView()
            }
        }
    }
}
