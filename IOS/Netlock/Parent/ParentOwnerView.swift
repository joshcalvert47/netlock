import Observation
import SwiftUI
import UIKit

/// Owner-only state. The owner password is never kept here: only the owner
/// session token, in a separate Keychain account from the parent token.
@MainActor
@Observable
final class OwnerModel {
    private enum Key {
        static let tokenAccount = "ownerToken"
        static let tokenExpiresAt = "ownerTokenExpiresAt"
    }

    private let defaults = UserDefaults.standard
    private(set) var token: String?
    private(set) var expiresAt: Date?
    private(set) var codes: [OwnerCodeRecord] = []
    private(set) var totals: OwnerCodeTotals?
    private(set) var isLoading = false
    private(set) var isSubmitting = false
    var errorText: String?
    /// The parent token of the admin account. The server accepts it on the
    /// owner routes, so an admin needs no separate owner password or session.
    private(set) var externalToken: String?

    init() {
        restoreSession()
    }

    var isAdmin: Bool {
        guard let externalToken else { return false }
        return !externalToken.isEmpty
    }

    /// The token used for owner calls: the admin parent token when present,
    /// else the separate owner password session.
    var effectiveToken: String? {
        if isAdmin { return externalToken }
        return token
    }

    var isSignedIn: Bool {
        if isAdmin { return true }
        return token != nil && (expiresAt ?? .distantPast) > Date()
    }

    /// Switches to admin mode (parent token) or back to the owner password.
    func useAdminToken(_ value: String?) {
        if let value, !value.isEmpty {
            externalToken = value
        } else {
            externalToken = nil
        }
        errorText = nil
    }

    /// Ends a local owner session when its expiry has passed.
    func checkSession() {
        guard !isAdmin else { return }
        guard token != nil, !isSignedIn else { return }
        clearSession()
        errorText = "Owner sign-in expired. Sign in again."
    }

    func signIn(password: String, serverURL: String) async -> Bool {
        guard !isSubmitting else { return false }
        let secret = password
        guard !secret.isEmpty else {
            errorText = "Enter the owner password."
            return false
        }
        guard let api = ParentAPI(urlString: serverURL) else {
            errorText = "The server address is not valid."
            return false
        }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let response = try await api.ownerLogin(password: secret)
            saveSession(token: response.token, expiresAt: response.expiresAt)
            errorText = nil
            await loadCodes(serverURL: serverURL, quiet: true)
            return true
        } catch is CancellationError {
            return false
        } catch {
            errorText = serverMessage(error)
            return false
        }
    }

    func signOut(serverURL: String) async {
        guard !isAdmin else {
            // The admin is signed in with the parent account, not an owner
            // session. Closing the screen is enough.
            errorText = nil
            return
        }
        let current = token
        clearSession()
        errorText = nil
        if let current, let api = ParentAPI(urlString: serverURL) {
            try? await api.ownerLogout(token: current)
        }
    }

    func loadCodes(serverURL: String, quiet: Bool = false) async {
        if !isAdmin, token != nil, !isSignedIn {
            checkSession()
            return
        }
        guard isSignedIn, let callToken = effectiveToken else { return }
        guard let api = ParentAPI(urlString: serverURL) else {
            if !quiet { errorText = "The server address is not valid." }
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await api.ownerCodes(token: callToken)
            if !isSignedIn {
                checkSession()
                return
            }
            codes = response.codes
            totals = response.totals
            errorText = nil
        } catch is CancellationError {
            return
        } catch {
            errorText = authenticatedMessage(error)
        }
    }

    /// Creates a code and returns the full code once. The server stores only
    /// its hash, so the screen must show this value now or it is lost.
    func createCode(
        extraChildren: Int,
        expiresInDays: Int,
        note: String,
        serverURL: String
    ) async -> String? {
        guard !isSubmitting else { return nil }
        if !isAdmin, token != nil, !isSignedIn {
            checkSession()
            return nil
        }
        guard isSignedIn, let token = effectiveToken else {
            errorText = "Sign in with the owner password first."
            return nil
        }
        guard (1...100).contains(extraChildren) else {
            errorText = "Enter 1 to 100 extra places."
            return nil
        }
        guard (1...180).contains(expiresInDays) else {
            errorText = "Enter 1 to 180 days until expiry."
            return nil
        }
        guard let api = ParentAPI(urlString: serverURL) else {
            errorText = "The server address is not valid."
            return nil
        }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let response = try await api.ownerCreateCode(
                token: token,
                extraChildren: extraChildren,
                expiresInDays: expiresInDays,
                note: note
            )
            codes.removeAll { $0.id == response.record.id }
            codes.insert(response.record, at: 0)
            errorText = nil
            return response.code
        } catch is CancellationError {
            return nil
        } catch {
            errorText = authenticatedMessage(error)
            return nil
        }
    }

    func revokeCode(id: String, serverURL: String) async -> Bool {
        guard !isSubmitting else { return false }
        if !isAdmin, token != nil, !isSignedIn {
            checkSession()
            return false
        }
        guard isSignedIn, let token = effectiveToken else {
            errorText = "Sign in with the owner password first."
            return false
        }
        guard let api = ParentAPI(urlString: serverURL) else {
            errorText = "The server address is not valid."
            return false
        }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let updated = try await api.ownerRevokeCode(token: token, id: id)
            if let index = codes.firstIndex(where: { $0.id == id }) {
                codes[index] = updated
            }
            errorText = nil
            return true
        } catch is CancellationError {
            return false
        } catch {
            errorText = authenticatedMessage(error)
            return false
        }
    }

    private func restoreSession() {
        guard let stored = ParentKeychain.string(for: Key.tokenAccount),
              let stamp = defaults.object(forKey: Key.tokenExpiresAt) as? Double
        else {
            clearSession()
            return
        }
        let expiry = Date(timeIntervalSince1970: stamp / 1000)
        guard expiry > Date() else {
            clearSession()
            return
        }
        token = stored
        expiresAt = expiry
    }

    private func saveSession(token value: String, expiresAt milliseconds: Double) {
        let expiry = Date(timeIntervalSince1970: milliseconds / 1000)
        token = value
        expiresAt = expiry
        ParentKeychain.set(value, for: Key.tokenAccount)
        defaults.set(milliseconds, forKey: Key.tokenExpiresAt)
    }

    private func clearSession() {
        token = nil
        expiresAt = nil
        codes = []
        totals = nil
        ParentKeychain.set(nil, for: Key.tokenAccount)
        defaults.removeObject(forKey: Key.tokenExpiresAt)
    }

    private func serverMessage(_ error: Error) -> String {
        if let apiError = error as? ParentAPIError {
            return apiError.message
        }
        return error.localizedDescription
    }

    private func authenticatedMessage(_ error: Error) -> String {
        if let apiError = error as? ParentAPIError, apiError.status == 401 {
            if isAdmin {
                return apiError.message
            }
            clearSession()
            return "Owner sign-in expired. Sign in again."
        }
        return serverMessage(error)
    }
}

struct ParentOwnerView: View {
    let workerURL: String
    /// Parent token of the admin account. When set, the owner console opens
    /// directly without an owner password or a separate owner login.
    var adminToken: String? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var owner = OwnerModel()
    @State private var password = ""
    @State private var extraPlacesText = "1"
    @State private var expiresDaysText = "30"
    @State private var note = ""
    @State private var oneTimeCode: String?
    @State private var copied = false
    @State private var formError: String?
    @State private var revokingId: String?

    /// True when the signed-in parent account is the admin account.
    private var isAdminMode: Bool {
        !(adminToken ?? "").isEmpty
    }

    private var isSignedIn: Bool {
        isAdminMode || owner.isSignedIn
    }

    var body: some View {
        ZStack {
        NavigationStack {
            ParentDetailScaffold(
                symbol: "lock.shield.fill",
                title: "Owner access",
                subtitle: isAdminMode ? "Signed in as admin" : (owner.isSignedIn ? "Signed in" : "Restricted"),
                isRefreshing: owner.isLoading,
                onRefresh: isSignedIn
                    ? { Task { await owner.loadCodes(serverURL: workerURL) } }
                    : nil
            ) {
                if isSignedIn {
                    signedInContent
                } else {
                    signedOutContent
                }
            }
            .task {
                owner.useAdminToken(adminToken)
                owner.checkSession()
                if isSignedIn {
                    await owner.loadCodes(serverURL: workerURL)
                }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    owner.checkSession()
                }
            }
            .onChange(of: owner.isSignedIn) { _, signedIn in
                if !signedIn {
                    password = ""
                    oneTimeCode = nil
                    copied = false
                    formError = nil
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    password = ""
                }
            }
            .onDisappear {
                password = ""
                owner.useAdminToken(nil)
            }
        }
        if let code = oneTimeCode {
            newCodeOverlay(code)
        }
        }
    }

    // MARK: - New code overlay

    /// Shows the one-time code in the centre of the screen, so it is not lost
    /// above the scroll position of the form that made it.
    private func newCodeOverlay(_ code: String) -> some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {}
            VStack(spacing: 14) {
                Text("New extra-child code")
                    .font(.system(.title3, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
                Text(code)
                    .font(.system(.title2, design: .monospaced, weight: .bold))
                    .foregroundStyle(ParentTheme.accent)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        ParentTheme.accent.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: ParentTheme.cornerSmall, style: .continuous)
                    )
                Text("Copy this code now. It cannot be shown again after you close this window. A code never gives owner access.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        Text(copied ? "Copied" : "Copy Code")
                    }
                }
                .buttonStyle(ParentGlassButtonStyle())
                if copied {
                    Text("Copied to the clipboard.")
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(ParentTheme.body)
                }
                Button {
                    copied = false
                    oneTimeCode = nil
                } label: {
                    Text("Done")
                }
                .buttonStyle(ParentGlassButtonStyle(prominent: false))
            }
            .padding(20)
            .frame(maxWidth: 420)
            .background(
                ParentTheme.card,
                in: RoundedRectangle(cornerRadius: ParentTheme.corner, style: .continuous)
            )
            .padding(24)
        }
    }

    // MARK: - Signed out

    @ViewBuilder
    private var signedOutContent: some View {
        ParentCard {
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(ParentTheme.accent.opacity(0.12))
                    Circle()
                        .strokeBorder(ParentTheme.accent.opacity(0.25), lineWidth: 1)
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(ParentTheme.accent)
                }
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)

                Text("Owner sign-in")
                    .font(.system(.title3, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
                Text("This area is for the app owner. Sign in with the owner password to manage extra-child codes.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }

        ParentCard {
            HStack(spacing: 12) {
                ParentSymbolTile(symbol: "key.fill", tint: ParentTheme.accent)
                SecureField("Owner password", text: $password)
                    .font(.system(.callout, design: .rounded, weight: .semibold))
                    .foregroundStyle(ParentTheme.ink)
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit(signIn)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                ParentTheme.track.opacity(0.6),
                in: RoundedRectangle(cornerRadius: ParentTheme.cornerSmall, style: .continuous)
            )

            errorCard

            Button(action: signIn) {
                HStack(spacing: 8) {
                    if owner.isSubmitting {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    } else {
                        Image(systemName: "lock.open.fill")
                    }
                    Text(owner.isSubmitting ? "Signing In…" : "Sign In")
                }
            }
            .buttonStyle(ParentGlassButtonStyle())
            .disabled(password.isEmpty || owner.isSubmitting)

            Text("The password is sent only to the server. It is never saved on this phone. Extra-child codes do not work here.")
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(ParentTheme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Signed in

    @ViewBuilder
    private var signedInContent: some View {
        if isAdminMode {
            ParentCardGroup(
                title: "Admin account",
                footer: "Signed in with the admin parent account. The owner console can make and revoke extra-child codes. Close this screen to return to your family; your parent sign-in stays on."
            ) {
                ParentStatusRow(
                    symbol: "person.crop.circle.badge.checkmark",
                    title: "Signed in as",
                    value: "Admin",
                    isOn: true
                )
            }
        } else {
            ParentCardGroup(
                title: "Owner session",
                footer: "Owner sign-in can only make and revoke extra-child codes. It cannot read a family's children, settings, or reports."
            ) {
                ParentStatusRow(
                    symbol: "key.fill",
                    title: "Owner sign-in",
                    value: "On",
                    isOn: true
                )
                Divider()
                ParentStatusRow(
                    symbol: "clock.fill",
                    title: "Valid until",
                    value: owner.expiresAt?.formatted(date: .abbreviated, time: .shortened) ?? "Soon"
                )
                Divider()
                Button(role: .destructive) {
                    password = ""
                    oneTimeCode = nil
                    copied = false
                    formError = nil
                    Task { await owner.signOut(serverURL: workerURL) }
                } label: {
                    ParentCardRow(
                        symbol: "rectangle.portrait.and.arrow.right",
                        tint: ParentTheme.red,
                        title: "Sign Out",
                        valueTint: ParentTheme.red,
                        showsChevron: false
                    )
                }
                .buttonStyle(ParentPressableStyle())
                .tint(ParentTheme.red)
                .disabled(owner.isSubmitting)
            }
        }

        errorCard

        ParentCardGroup(
            title: "Test the child view",
            footer: "Opens the child screens on this phone for testing, without changing the app mode. Changes you make there apply to this phone. Use Back to Parent at the top to return."
        ) {
            Button {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    NotificationCenter.default.post(name: .netlockPreviewChild, object: nil)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "iphone")
                    Text("Open Child View")
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(ParentGlassButtonStyle(prominent: false))
        }

        ParentCardGroup(
            title: "Make an extra-child code",
            footer: "Each code works once. It adds the places when a parent redeems it. A code never gives owner access."
        ) {
            HStack(spacing: 12) {
                ParentSymbolTile(symbol: "plus.circle.fill", tint: ParentTheme.accent)
                Text("Extra places")
                    .font(.system(.callout, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
                Spacer(minLength: 8)
                TextField("1", text: $extraPlacesText)
                    .font(.system(.callout, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 64)
            }
            Divider()
            HStack(spacing: 12) {
                ParentSymbolTile(symbol: "calendar", tint: ParentTheme.accent)
                Text("Days until expiry")
                    .font(.system(.callout, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
                Spacer(minLength: 8)
                TextField("30", text: $expiresDaysText)
                    .font(.system(.callout, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 64)
            }
            Divider()
            CardField(
                symbol: "note.text",
                placeholder: "Private note (optional)",
                text: $note,
                capitalization: .sentences,
                keyboardType: .default
            )
            if let formError {
                Text(formError)
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: createCode) {
                HStack(spacing: 8) {
                    if owner.isSubmitting {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    } else {
                        Image(systemName: "ticket.fill")
                    }
                    Text(owner.isSubmitting ? "Creating…" : "Create Code")
                }
            }
            .buttonStyle(ParentGlassButtonStyle())
            .disabled(owner.isSubmitting)
        }

        ParentCardGroup(
            title: "Codes",
            footer: "Codes are shown only once. Active codes can be revoked before a family redeems them. A used code cannot be taken back."
        ) {
            if owner.codes.isEmpty {
                Text("No codes yet.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(owner.codes) { record in
                    codeRow(record)
                    Divider()
                }
            }
        }
    }

    @ViewBuilder
    private var errorCard: some View {
        if let message = owner.errorText, !message.isEmpty {
            ParentCard {
                HStack(alignment: .top, spacing: 12) {
                    ParentSymbolTile(symbol: "exclamationmark.triangle.fill", tint: ParentTheme.red)
                    Text(message)
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(ParentTheme.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func codeRow(_ record: OwnerCodeRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                ParentSymbolTile(symbol: "ticket.fill", tint: statusTint(record.status))
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.note.isEmpty ? "Extra-child code" : record.note)
                        .font(.system(.callout, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)
                    Text(record.extraChildren == 1 ? "1 extra child place" : "\(record.extraChildren) extra child places")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(ParentTheme.body)
                }
                Spacer(minLength: 8)
                ParentStatusBadge(text: record.statusLabel, tint: statusTint(record.status))
            }
            Text(record.detailText)
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(ParentTheme.body)
                .fixedSize(horizontal: false, vertical: true)
            if record.status == "active" {
                Button(role: .destructive) {
                    revoke(record)
                } label: {
                    Text(revokingId == record.id ? "Revoking…" : "Revoke Code")
                        .font(.system(.footnote, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                }
                .buttonStyle(ParentGlassButtonStyle(prominent: false, tint: ParentTheme.red))
                .disabled(revokingId != nil || owner.isSubmitting)
            }
        }
    }

    private func statusTint(_ status: String) -> Color {
        switch status {
        case "active": return ParentTheme.accent
        case "revoked": return ParentTheme.red
        case "expired": return ParentTheme.orange
        default: return ParentTheme.body
        }
    }

    private func signIn() {
        guard !owner.isSubmitting else { return }
        let secret = password
        password = ""
        formError = nil
        Task {
            _ = await owner.signIn(password: secret, serverURL: workerURL)
            password = ""
        }
    }

    private func createCode() {
        guard !owner.isSubmitting else { return }
        formError = nil
        copied = false
        let places = Int(extraPlacesText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        guard (1...100).contains(places) else {
            formError = "Enter 1 to 100 extra places."
            return
        }
        let days = Int(expiresDaysText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        guard (1...180).contains(days) else {
            formError = "Enter 1 to 180 days until expiry."
            return
        }
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanNote.count <= 80 else {
            formError = "Keep the note to 80 characters or fewer."
            return
        }
        Task {
            if let code = await owner.createCode(
                extraChildren: places,
                expiresInDays: days,
                note: cleanNote,
                serverURL: workerURL
            ) {
                oneTimeCode = code
                copied = false
                note = ""
            }
        }
    }

    private func revoke(_ record: OwnerCodeRecord) {
        guard revokingId == nil else { return }
        revokingId = record.id
        Task {
            _ = await owner.revokeCode(id: record.id, serverURL: workerURL)
            revokingId = nil
        }
    }
}
