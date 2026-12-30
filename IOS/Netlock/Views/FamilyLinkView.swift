import SwiftUI
import UIKit

/// The sheet a parent uses on the child phone to link it to their own phone.
/// It shows the 8-character code and a live countdown. Once linked, the child
/// can also ask a parent to allow a blocked site.
struct FamilyLinkSheet: View {
    @Environment(ProtectionModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var siteDomain = ""
    @State private var siteNote = ""
    @State private var phoneNameDraft = ""
    @State private var isSending = false
    private let requestTemplates = [
        "youtube.com", "wikipedia.org", "google.com", "khanacademy.org", "bbc.co.uk",
    ]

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

                phoneNameCard

                if family.linked {
                    linkedCard
                    askParentCard
                    requestListCard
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
        .onAppear { phoneNameDraft = family.phoneName }
    }

    // MARK: - Cards

    private var phoneNameCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Phone name")
                .font(.system(.subheadline, weight: .bold))
                .foregroundStyle(Theme.ink)

            Text("The parent phone shows this name. Leave it empty to use this phone's name.")
                .font(.footnote)
                .foregroundStyle(Theme.body)
                .fixedSize(horizontal: false, vertical: true)

            TextField(FamilyLinkController.deviceName, text: $phoneNameDraft)
                .font(.system(.subheadline, weight: .semibold))
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Theme.track.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous))
                .onChange(of: phoneNameDraft) { _, value in
                    if value.count > 60 {
                        phoneNameDraft = String(value.prefix(60))
                    }
                }

            Button {
                Task { await family.savePhoneName(phoneNameDraft, model: model) }
            } label: {
                Text("Save Phone Name")
            }
            .buttonStyle(GlassButtonStyle(prominent: false))
            .disabled(phoneNameDraft.trimmingCharacters(in: .whitespacesAndNewlines) == family.phoneName)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sectionCard()
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Link this phone to a parent phone")
                .font(.system(.subheadline, weight: .bold))
                .foregroundStyle(Theme.ink)

            Text("Check the phone name above. It is the name the parent phone shows. Tap the button to get an 8-character code. Type that code on the parent phone in Netlock (Parent mode).")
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
                .font(.system(.subheadline, weight: .bold))
                .foregroundStyle(Theme.ink)

            Text(spacedCode(family.linkCode ?? ""))
                .font(.system(.largeTitle, design: .monospaced, weight: .bold))
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .textSelection(.enabled)
                .accessibilityLabel("Link code \((family.linkCode ?? "").map(String.init).joined(separator: " "))")

            if let code = family.linkCode, family.codeSecondsLeft > 0,
               let qr = QRCode.pairImage(for: code) {
                VStack(spacing: 8) {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 176, height: 176)
                        .padding(10)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityLabel("Link code QR image")
                    Text("Scan this with the parent phone, or type the code.")
                        .font(.footnote)
                        .foregroundStyle(Theme.body)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
            }

            TimelineView(.periodic(from: .now, by: 1)) { _ in
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .foregroundStyle(Theme.body)
                    Text(family.codeSecondsLeft > 0
                         ? "Code expires in \(family.codeCountdown)"
                         : "Code expired")
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(family.codeSecondsLeft > 0 ? Theme.body : Theme.red)
                        .monospacedDigit()
                }
            }

            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Waiting for a parent to enter the code…")
                    .font(.system(.subheadline, weight: .semibold))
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
                    .font(.system(.title, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Linked to \(family.parentName ?? "a parent phone")")
                        .font(.system(.body, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    if let last = family.lastSyncAt {
                        Text("Last sync \(last.formatted(.relative(presentation: .named)))")
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(Theme.body)
                    } else {
                        Text("Waiting for the first sync")
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(Theme.body)
                    }
                    if let message = family.lastSyncMessage {
                        Label(message, systemImage: "checkmark.circle.fill")
                            .font(.system(.footnote, weight: .semibold))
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

    // MARK: - Ask a parent for a site

    private var askParentCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ask a parent for a site")
                .font(.system(.subheadline, weight: .bold))
                .foregroundStyle(Theme.ink)

            Text("Type a blocked site or pick one below. Your parent gets a notification and can allow it for a time or say no.")
                .font(.footnote)
                .foregroundStyle(Theme.body)
                .fixedSize(horizontal: false, vertical: true)

            Text("Quick picks")
                .font(.system(.caption, weight: .bold))
                .foregroundStyle(Theme.body)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(requestTemplates, id: \.self) { site in
                        Button {
                            siteDomain = site
                        } label: {
                            Text(site)
                                .font(.system(.caption, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Theme.accent.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !model.blockedDomains.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.blockedDomains.prefix(12), id: \.self) { site in
                            Button {
                                siteDomain = site
                            } label: {
                                Text(site)
                                    .font(.system(.caption, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Theme.accent.opacity(0.12), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            TextField("Site, like mathsisfun.com", text: $siteDomain)
                .font(.system(.subheadline, weight: .semibold))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Theme.track.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous))

            TextField("Note for your parent (optional)", text: $siteNote)
                .font(.system(.subheadline, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Theme.track.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous))

            Button {
                Task {
                    isSending = true
                    let sent = await family.requestSite(domain: siteDomain, note: siteNote)
                    isSending = false
                    if sent {
                        siteDomain = ""
                        siteNote = ""
                    }
                }
            } label: {
                Text(isSending || family.isRequesting ? "Sending…" : "Send Request")
            }
            .buttonStyle(GlassButtonStyle(prominent: false))
            .disabled(
                isSending
                    || family.isRequesting
                    || siteDomain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || family.openRequestCount >= 5
            )

            if family.openRequestCount >= 5 {
                Text("You already have 5 open requests. Wait for a parent to answer.")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.body)
            }

            Divider()

            Text("Need more time today?")
                .font(.system(.subheadline, weight: .bold))
                .foregroundStyle(Theme.ink)

            if model.dailyLimitMinutes > 0 {
                Text("Ask your parent for 15 more minutes on the daily limit.")
                    .font(.footnote)
                    .foregroundStyle(Theme.body)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { _ = await family.requestMoreTime(model: model) }
                } label: {
                    Text(family.isAskingMoreTime ? "Sending…" : "Ask for 15 More Minutes")
                }
                .buttonStyle(GlassButtonStyle(prominent: false))
                .disabled(family.isAskingMoreTime)
            } else {
                Text("No daily limit is set by your parent.")
                    .font(.footnote)
                    .foregroundStyle(Theme.body)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sectionCard()
    }

    private var requestListCard: some View {
        let items = Array(family.requests.prefix(10))
        return Group {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Your site requests")
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(Theme.ink)

                    ForEach(items) { request in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: symbol(for: request.state))
                                .font(.system(.callout, weight: .semibold))
                                .foregroundStyle(tint(for: request.state))
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(request.domain)
                                    .font(.system(.subheadline, weight: .semibold))
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                Text(request.stateText)
                                    .font(.system(.caption, weight: .semibold))
                                    .foregroundStyle(Theme.body)
                            }
                            Spacer(minLength: 0)
                        }
                        if request.id != items.last?.id {
                            Divider()
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .sectionCard()
            }
        }
    }

    private func tint(for state: String) -> Color {
        switch state {
        case "allowed": return Theme.accent
        case "denied": return Theme.red
        default: return Theme.orange
        }
    }

    private func symbol(for state: String) -> String {
        switch state {
        case "allowed": return "checkmark.circle.fill"
        case "denied": return "xmark.circle.fill"
        default: return "clock.fill"
        }
    }

    private func spacedCode(_ code: String) -> String {
        code.map(String.init).joined(separator: " ")
    }
}
