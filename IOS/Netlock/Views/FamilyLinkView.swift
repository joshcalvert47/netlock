import SwiftUI

/// The sheet a parent uses on the child phone to link it to their own phone.
/// It shows the 8-character code and a live countdown.
struct FamilyLinkSheet: View {
    @Environment(ProtectionModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var family: FamilyLinkController { model.family }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                    Spacer(minLength: 0)
                }

                HStack(spacing: 12) {
                    SymbolTile(symbol: "person.2.fill", tint: Theme.accent)
                    Text("Link to a Parent")
                        .font(.title2.bold())
                        .foregroundStyle(Theme.ink)
                }

                if family.linked {
                    linkedCard
                } else if family.linkCode != nil {
                    codeCard
                } else {
                    setupCard
                }

                if let error = family.lastError {
                    Text(error)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text("The parent phone can change the adult filter, the skin filter, blocked and allowed sites, quiet hours, the daily limit, the restriction pause and the app locks. Changes apply on this phone automatically and a notification says when it has synced with the parent. It cannot see browsing history. The filter keeps working when the phone is offline.")
                    .font(.footnote)
                    .foregroundStyle(Theme.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .themeBackdrop()
        .presentationDetents([.medium, .large])
    }

    // MARK: - Cards

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Link this phone to a parent phone")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.ink)

            Text("Tap the button to get an 8-character code. Type that code on the parent phone in Netlock Parent.")
                .font(.footnote)
                .foregroundStyle(Theme.body)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                Task { await family.beginPairing(model: model) }
            } label: {
                Text(family.isPairing ? "Getting a code…" : "Get Link Code")
            }
            .buttonStyle(GlassButtonStyle())
            .disabled(family.isPairing)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sectionCard()
    }

    private var codeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Enter this code on the parent phone")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.ink)

            Text(spacedCode(family.linkCode ?? ""))
                .font(.system(size: 34, weight: .bold, design: .monospaced))
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .textSelection(.enabled)
                .accessibilityLabel("Link code \((family.linkCode ?? "").map(String.init).joined(separator: " "))")

            TimelineView(.periodic(from: .now, by: 1)) { _ in
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .foregroundStyle(Theme.body)
                    Text(family.codeSecondsLeft > 0
                         ? "Code expires in \(family.codeCountdown)"
                         : "Code expired")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(family.codeSecondsLeft > 0 ? Theme.body : Theme.red)
                        .monospacedDigit()
                }
            }

            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Waiting for a parent to enter the code…")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.body)
            }

            Button(role: .destructive) {
                family.cancelPairing()
            } label: {
                Text("Cancel")
            }
            .buttonStyle(GlassButtonStyle(prominent: false))
            .tint(Theme.red)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sectionCard()
    }

    private var linkedCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Linked to \(family.parentName ?? "a parent phone")")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    if let last = family.lastSyncAt {
                        Text("Last sync \(last.formatted(.relative(presentation: .named)))")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.body)
                    } else {
                        Text("Waiting for the first sync")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.body)
                    }
                    if let message = family.lastSyncMessage {
                        Label(message, systemImage: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }
            }

            Button {
                Task { await family.tick(model: model, force: true) }
            } label: {
                Text(family.isSyncing ? "Syncing…" : "Sync Now")
            }
            .buttonStyle(GlassButtonStyle(prominent: false))
            .disabled(family.isSyncing)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sectionCard()
    }

    private func spacedCode(_ code: String) -> String {
        code.map(String.init).joined(separator: " ")
    }
}
