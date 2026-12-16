import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(ProtectionModel.self) private var model

    @State private var showSetup = false
    @State private var showChange = false
    @State private var showOnboarding = false
    @State private var newDomain = ""
    @State private var newKeyword = ""
    @State private var pinRequest: PINRequest?
    @State private var recoverySet = PINStore.shared.hasRecovery
    @State private var recoverySecret: String?

    var body: some View {
        ScreenScaffold(
            symbol: "gearshape.fill",
            title: "Settings",
            subtitle: model.pinSet ? "Parent PIN set" : "Parent PIN not set"
        ) {
            CardGroup(
                title: "Parent PIN",
                footer: "Required before protection can be turned off."
            ) {
                if model.pinSet {
                    StatusRow(
                        symbol: "person.badge.key",
                        title: "Parent PIN",
                        value: "On",
                        isOn: true
                    )

                    Divider()

                    Button {
                        showChange = true
                    } label: {
                        CardRow(
                            symbol: "key",
                            title: "Change PIN",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)

                    Divider()

                    Button(role: .destructive) {
                        pinRequest = PINRequest(
                            title: "Enter your parent PIN to turn the PIN off."
                        ) {
                            PINStore.shared.remove()
                            PINStore.shared.clearRecovery()
                            recoverySet = false
                            recoverySecret = nil
                            await model.refresh()
                        }
                    } label: {
                        CardRow(
                            symbol: "key.slash",
                            tint: Theme.red,
                            title: "Turn off PIN",
                            valueTint: Theme.red,
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(Theme.red)
                } else {
                    Button {
                        showSetup = true
                    } label: {
                        CardRow(
                            symbol: "person.badge.key",
                            title: "Set a Parent PIN",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)
                }
            }

            CardGroup(
                title: "Authenticator recovery",
                footer: "Recovery uses a 6-digit code from your authenticator app. It clears a forgotten PIN. The secret is shown only once, so keep it somewhere safe."
            ) {
                if recoverySet {
                    Button {
                        recoverySecret = PINStore.shared.recoverySecret
                    } label: {
                        CardRow(
                            symbol: "key.horizontal",
                            title: "Show secret",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)

                    Divider()

                    Button(role: .destructive) {
                        PINStore.shared.clearRecovery()
                        recoverySet = false
                        recoverySecret = nil
                    } label: {
                        CardRow(
                            symbol: "key.slash",
                            tint: Theme.red,
                            title: "Turn off recovery",
                            valueTint: Theme.red,
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(Theme.red)
                } else {
                    Button {
                        guard model.pinSet else {
                            model.message = "Set a parent PIN first."
                            return
                        }
                        let secret = Totp.newSecret()
                        PINStore.shared.enableRecovery(secret)
                        recoverySet = true
                        recoverySecret = secret
                    } label: {
                        CardRow(
                            symbol: "key.horizontal",
                            title: "Set up authenticator recovery",
                            showsChevron: false
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .tint(.primary)
                }
            }

            CardGroup(
                title: "System settings",
                footer: "Setup asks you to confirm the passcode is set. A passcode a parent set through iCloud Family Sharing counts. It is the only way to stop these settings being changed in the Settings app."
            ) {
                CardRow(
                    symbol: "key.fill",
                    title: "Screen Time passcode",
                    value: model.screenTimePasscodeConfirmed ? "Confirmed" : "Not confirmed",
                    valueTint: model.screenTimePasscodeConfirmed ? Theme.accent : Theme.red,
                    showsChevron: false
                )

                Divider()

                SettingsPathRow(target: .screenTime)
            }

            CardGroup(
                title: "Extra blocked sites",
                footer: "Up to 50 sites, on top of the built-in filter."
            ) {
                if model.blockedDomains.isEmpty {
                    Text("Nothing added yet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                ForEach(model.blockedDomains, id: \.self) { domain in
                    HStack(spacing: 12) {
                        SymbolTile(symbol: "globe", tint: .secondary)
                        Text(domain)
                            .font(.subheadline)
                        Spacer(minLength: 8)
                        Button {
                            remove(domain)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.body)
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(domain)")
                    }
                }

                Divider()

                HStack(spacing: 12) {
                    SymbolTile(symbol: "plus", tint: .secondary)
                    TextField("Add a site", text: $newDomain)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .submitLabel(.done)
                        .onSubmit(addDomain)
                    Button("Add", action: addDomain)
                        .buttonStyle(.borderless)
                        .fontWeight(.semibold)
                        .disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            CardGroup(
                title: "Keyword filter",
                footer: "On by default and cannot be turned off. A site with one of these words in its name is blocked. In Safari, a search for a word, or a web image with the word in its link, is blocked too. You can add up to 50 words of your own."
            ) {
                LabeledContent(
                    "Built-in keywords",
                    value: "\(NetlockShared.defaultKeywords.count), always on"
                )
                .font(.subheadline)

                ForEach(model.userKeywords, id: \.self) { keyword in
                    HStack(spacing: 12) {
                        SymbolTile(symbol: "text.magnifyingglass", tint: .secondary)
                        Text(keyword)
                            .font(.subheadline)
                        Spacer(minLength: 8)
                        Button {
                            removeKeyword(keyword)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.body)
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(keyword)")
                    }
                }

                Divider()

                HStack(spacing: 12) {
                    SymbolTile(symbol: "plus", tint: .secondary)
                    TextField("Add a word", text: $newKeyword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(addKeyword)
                    Button("Add", action: addKeyword)
                        .buttonStyle(.borderless)
                        .fontWeight(.semibold)
                        .disabled(newKeyword.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            CardGroup(title: "Setup") {
                Button {
                    showOnboarding = true
                } label: {
                    CardRow(
                        symbol: "checklist",
                        title: "Run Setup Again",
                        showsChevron: false
                    )
                }
                .buttonStyle(PressableStyle())
                .tint(.primary)
            }
        }
        .refreshable { await model.reload() }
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
        .sheet(item: Binding(
            get: { recoverySecret.map(RecoverySheet.init(secret:)) },
            set: { if $0 == nil { recoverySecret = nil } }
        )) { item in
            RecoverySecretView(secret: item.secret)
        }
        .task {
            recoverySet = PINStore.shared.hasRecovery
            await model.refresh()
        }
    }

    // MARK: - Actions

    private func addDomain() {
        guard !newDomain.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.addBlockedDomain(newDomain)
        newDomain = ""
    }

    private func addKeyword() {
        guard !newKeyword.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.addKeyword(newKeyword)
        newKeyword = ""
    }

    private func removeKeyword(_ keyword: String) {
        guard model.pinSet else {
            model.removeKeyword(keyword)
            return
        }
        pinRequest = PINRequest(
            title: "Enter your parent PIN to remove a keyword."
        ) {
            model.removeKeyword(keyword)
        }
    }

    private func remove(_ domain: String) {
        guard model.pinSet else {
            model.removeBlockedDomain(domain)
            return
        }
        pinRequest = PINRequest(
            title: "Enter your parent PIN to remove a blocked site."
        ) {
            model.removeBlockedDomain(domain)
        }
    }
}

private struct RecoverySheet: Identifiable {
    let id = UUID()
    let secret: String

    init(secret: String) {
        self.secret = secret
    }
}

/// Shows the authenticator secret once, with the code it produces now and the
/// link an authenticator app reads.
private struct RecoverySecretView: View {
    let secret: String

    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var now: Date { .now }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button("Done") { dismiss() }
                    .fontWeight(.semibold)
                Spacer(minLength: 0)
            }

            Text("Authenticator recovery")
                .font(.title2.bold())

            Text("Add this secret to Google Authenticator, Authy or another authenticator app. Keep that app somewhere safe. The secret is shown only here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text("SECRET")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
            Text(secret)
                .font(.system(size: 16, weight: .semibold, design: .monospaced))
                .textSelection(.enabled)

            Text("LINK")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
            Text(Totp.uri(secret: secret))
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)

            Button {
                UIPasteboard.general.string = Totp.uri(secret: secret)
                copied = true
            } label: {
                Text(copied ? "Copied link" : "Copy link")
            }
            .buttonStyle(GlassButtonStyle(prominent: false))

            Spacer(minLength: 0)
        }
        .padding(20)
        .presentationDetents([.medium, .large])
    }
}
