import Foundation
import Observation
import UIKit

/// One alert row: an event with the child it came from.
struct ChildAlert: Identifiable, Equatable {
    let id: String
    let child: ChildRecord
    let event: ChildEvent
}

/// What an email sign-in or sign-up needs next.
enum ParentAuthOutcome: Equatable {
    /// Signed in: the parent token and child list are saved.
    case ok
    /// The email needs a 6-digit code. The server has sent one.
    case verifyRequired
    /// Nothing changed. `message` holds the reason to show.
    case failed
}

/// State for the parent app: the parent token and the list of linked
/// children. Everything shown comes from the server; the token lives in the
/// Keychain and never leaves the phone except in the Authorization header.
@MainActor
@Observable
final class ParentModel {
    /// The public server. Override with the FamilyServerURL Info.plist key.
    static let serverURL = "https://netlock.jcalv.workers.dev"

    private enum Key {
        static let token = "parentToken"
        static let tokenAccount = "parentToken"
        static let tokenBackup = "parentTokenBackup"
        static let tokenExpiresAt = "parentTokenExpiresAt"
        static let acceptedRequests = "acceptedRequests"
        static let cachedChildren = "cachedChildren"
        static let cachedExtraChildren = "cachedExtraChildren"
        static let cachedMaxChildren = "cachedMaxChildren"
        static let accountEmail = "accountEmail"
        static let isOwner = "accountIsOwner"
        static func seen(_ childId: String) -> String { "seenEvents.\(childId)" }
        static func viewed(_ childId: String) -> String { "viewedEvents.\(childId)" }
    }

    private let defaults = UserDefaults.standard

    /// The server address: the Info.plist override when set, else the default.
    var workerURL: String {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "FamilyServerURL") as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return Self.serverURL
    }
    private(set) var token: String?
    private(set) var tokenExpiresAt: Date?
    private(set) var children: [ChildRecord] = []
    private(set) var isRefreshing = false
    private(set) var isWorking = false
    private(set) var pushRegistered = false
    /// True when the last refresh failed and the shown data comes from the
    /// local cache.
    private(set) var isOffline = false
    /// Child capacity for this family. Extra places come from redeemed
    /// extra-child codes and belong to the family.
    static let baseChildLimit = 2
    private(set) var extraChildren = 0
    private(set) var maxChildren = ParentModel.baseChildLimit
    private(set) var childCount = 0
    /// Alert types this parent phone wants to receive. Saved on the server too.
    private(set) var alertFilters = AlertFilters.defaults
    /// Email address of the parent account this family is linked to, when one
    /// exists. nil means the family is linked without an email account yet.
    private(set) var accountEmail: String?
    /// True when the signed-in account is the admin account. The parent token
    /// then opens the owner console without a separate owner password.
    private(set) var isOwner = false
    /// Pending invitations for other parents in this family.
    private(set) var invites: [ParentInviteRecord] = []
    var message: String?

    init() {
        // Move a token from an older build out of UserDefaults into the Keychain.
        if let stored = ParentKeychain.string(for: Key.tokenAccount) {
            token = stored
        } else if let backup = defaults.string(forKey: Key.tokenBackup) {
            // Keep the session after an update if the Keychain item is missing.
            ParentKeychain.set(backup, for: Key.tokenAccount)
            token = backup
        } else if let legacy = defaults.string(forKey: Key.token) {
            ParentKeychain.set(legacy, for: Key.tokenAccount)
            defaults.removeObject(forKey: Key.token)
            token = legacy
        }
        if let stamp = defaults.object(forKey: Key.tokenExpiresAt) as? Double {
            tokenExpiresAt = Date(timeIntervalSince1970: stamp / 1000)
        }
        // Show the last known children at once when the app opens offline.
        if token != nil,
           let data = defaults.data(forKey: Key.cachedChildren),
           let cached = try? JSONDecoder().decode([ChildRecord].self, from: data) {
            children = cached
            childCount = cached.count
        }
        if token != nil {
            extraChildren = max(0, defaults.integer(forKey: Key.cachedExtraChildren))
            maxChildren = Self.baseChildLimit + extraChildren
            accountEmail = defaults.string(forKey: Key.accountEmail)
            isOwner = defaults.bool(forKey: Key.isOwner)
        }
        ParentNotifier.onForegroundPush = { [weak self] childId, eventId in
            self?.markPushedSeen(childId: childId, eventId: eventId)
        }
        ParentPush.onToken = { [weak self] _ in
            Task { await self?.registerPush() }
        }
        ParentNotifier.requestAuthorization()
    }

    // MARK: - Derived state

    var api: ParentAPI? {
        ParentAPI(urlString: workerURL)
    }

    var hasServer: Bool {
        api != nil
    }

    var isPaired: Bool {
        token != nil
    }

    /// True when a parent email account is signed in on this phone. Parent
    /// mode needs an account, so a link without one is not usable.
    var isSignedIn: Bool {
        token != nil && accountEmail != nil
    }

    func child(_ id: String) -> ChildRecord? {
        children.first { $0.childId == id }
    }

    /// Forgets this parent phone locally. Sign out also ends the session on
    /// the server; when it was the last parent phone, the children unlink.
    func disconnect() {
        token = nil
        tokenExpiresAt = nil
        children = []
        pushRegistered = false
        isOffline = false
        extraChildren = 0
        maxChildren = Self.baseChildLimit
        childCount = 0
        alertFilters = .defaults
        accountEmail = nil
        isOwner = false
        invites = []
        ParentKeychain.set(nil, for: Key.tokenAccount)
        defaults.removeObject(forKey: Key.token)
        defaults.removeObject(forKey: Key.tokenBackup)
        defaults.removeObject(forKey: Key.tokenExpiresAt)
        defaults.removeObject(forKey: Key.cachedChildren)
        defaults.removeObject(forKey: Key.cachedExtraChildren)
        defaults.removeObject(forKey: Key.cachedMaxChildren)
        defaults.removeObject(forKey: Key.accountEmail)
        defaults.removeObject(forKey: Key.isOwner)
    }

    /// Ends this phone's server link and removes its push device. When this
    /// was the last signed-in parent phone, the server unlinks the children.
    /// Then the token is forgotten locally.
    func disconnectAndRevoke() async {
        if let api, let token {
            try? await api.removePush(token: token)
            try? await api.revoke(token: token)
        }
        disconnect()
    }

    // MARK: - Token storage

    private func saveToken(_ value: String, expiresAt: Double?) {
        token = value
        ParentKeychain.set(value, for: Key.tokenAccount)
        defaults.set(value, forKey: Key.tokenBackup)
        defaults.removeObject(forKey: Key.token)
        if let expiresAt {
            tokenExpiresAt = Date(timeIntervalSince1970: expiresAt / 1000)
            defaults.set(expiresAt, forKey: Key.tokenExpiresAt)
        }
    }

    // MARK: - Push

    /// Sends this phone's APNs token to the server. Best effort: push is
    /// an extra, polling still works when it is not configured.
    func registerPush() async {
        guard let api, let token, let deviceToken = ParentPush.deviceToken, !deviceToken.isEmpty else { return }
        do {
            try await api.registerPush(token: token, deviceToken: deviceToken)
            pushRegistered = true
        } catch let error as ParentAPIError where error.status == 401 {
            handle(error)
        } catch {
            // Keep polling; the next launch or token refresh tries again.
        }
    }

    /// Marks a pushed event as seen, so the polling refresh does not raise a
    /// second local notification for the same event.
    private func markPushedSeen(childId: String, eventId: String) {
        guard !childId.isEmpty, !eventId.isEmpty else { return }
        let key = Key.seen(childId)
        var ids = defaults.stringArray(forKey: key) ?? []
        if !ids.contains(eventId) {
            ids.append(eventId)
            store(ids, key: key)
        }
    }

    /// Marks events whose push is still in Notification Center as seen, so a
    /// refresh does not post a local notification for an alert already shown.
    private func markDeliveredPushesSeen() async {
        let delivered = await ParentNotifier.deliveredPushes()
        for (childId, eventId) in delivered {
            markPushedSeen(childId: childId, eventId: eventId)
        }
    }

    // MARK: - Pairing

    /// Claims a code shown on a child phone. The first claim creates the family
    /// and returns a token; later claims add more children to the same family.
    /// Pass `fromChildId` to move an existing child to a new phone and copy
    /// its settings, backups and week report.
    func claim(code: String, parentName: String, fromChildId: String? = nil) async -> Bool {
        guard let api else {
            message = "The server address is not valid."
            return false
        }
        guard token != nil else {
            message = "Create a parent account or sign in first."
            return false
        }
        let cleaned = code.uppercased().filter { $0.isLetter || $0.isNumber }
        guard cleaned.count == 8 else {
            message = "Enter the 8-character code shown on the child phone."
            return false
        }
        let name = parentName.trimmingCharacters(in: .whitespacesAndNewlines)
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await api.claim(
                code: cleaned,
                parentName: name.isEmpty ? FamilyLinkController.deviceName : name,
                token: token,
                fromChildId: fromChildId
            )
            saveToken(response.token, expiresAt: response.expiresAt)
            if let list = response.children {
                children = list
            }
            if let child = response.child, !children.contains(where: { $0.childId == child.childId }) {
                children.append(child)
            }
            childCount = children.count
            for child in children {
                seedSeenIfNeeded(child)
            }
            message = nil
            await registerPush()
            return true
        } catch is CancellationError {
            return false
        } catch {
            handle(error)
            return false
        }
    }

    // MARK: - Email account

    /// Clean, lower-case email text for the server and for display.
    static func cleanEmail(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Makes a new parent account and asks the server to email a 6-digit code.
    /// When this phone is already linked, the account attaches to this family.
    @discardableResult
    func signUp(email rawEmail: String, password: String, name: String?) async -> ParentAuthOutcome {
        guard let api else {
            message = "The server address is not valid."
            return .failed
        }
        let email = Self.cleanEmail(rawEmail)
        guard email.contains("@"), email.contains("."), email.count <= 254 else {
            message = "Enter a valid email address."
            return .failed
        }
        guard password.count >= 8 else {
            message = "Use at least 8 characters for the password."
            return .failed
        }
        let clean = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await api.signup(
                email: email,
                password: password,
                name: clean.isEmpty ? nil : clean,
                token: token
            )
            message = nil
            return .verifyRequired
        } catch is CancellationError {
            return .failed
        } catch {
            message = error.localizedDescription
            return .failed
        }
    }

    /// Confirms the 6-digit code from the signup email and signs this phone in.
    @discardableResult
    func verifyEmail(email rawEmail: String, code rawCode: String) async -> Bool {
        guard let api else {
            message = "The server address is not valid."
            return false
        }
        let email = Self.cleanEmail(rawEmail)
        let code = rawCode.filter { $0.isNumber }
        guard code.count == 6 else {
            message = "Enter the 6-digit code from the email."
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await api.verify(email: email, code: code)
            await completeAuth(response, email: email)
            return true
        } catch is CancellationError {
            return false
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    /// Sends a fresh 6-digit verify code to this email address.
    @discardableResult
    func resendCode(email rawEmail: String) async -> Bool {
        guard let api else {
            message = "The server address is not valid."
            return false
        }
        let email = Self.cleanEmail(rawEmail)
        guard email.contains("@") else {
            message = "Enter a valid email address."
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.resend(email: email)
            message = nil
            return true
        } catch is CancellationError {
            return false
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    /// Signs in to a parent account with email and password. A wrong password
    /// keeps this phone as it is; an unverified email returns `.verifyRequired`.
    @discardableResult
    func signIn(email rawEmail: String, password: String) async -> ParentAuthOutcome {
        guard let api else {
            message = "The server address is not valid."
            return .failed
        }
        let email = Self.cleanEmail(rawEmail)
        guard email.contains("@"), email.contains(".") else {
            message = "Enter a valid email address."
            return .failed
        }
        guard !password.isEmpty else {
            message = "Enter your password."
            return .failed
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await api.login(email: email, password: password)
            await completeAuth(response, email: email)
            return .ok
        } catch is CancellationError {
            return .failed
        } catch let error as ParentAPIError where error.verifyRequired {
            message = nil
            return .verifyRequired
        } catch {
            message = error.localizedDescription
            return .failed
        }
    }

    /// Asks the server to email a 6-digit password reset code. The server
    /// answers the same way whether or not the email has an account.
    @discardableResult
    func requestPasswordReset(email rawEmail: String) async -> Bool {
        guard let api else {
            message = "The server address is not valid."
            return false
        }
        let email = Self.cleanEmail(rawEmail)
        guard email.contains("@"), email.contains(".") else {
            message = "Enter a valid email address."
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.requestReset(email: email)
            message = nil
            return true
        } catch is CancellationError {
            return false
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    /// Sets a new password with the 6-digit reset code. Other parent phones in
    /// the family are signed out by the server; this phone gets a new token.
    @discardableResult
    func resetPassword(email rawEmail: String, code rawCode: String, newPassword: String) async -> Bool {
        guard let api else {
            message = "The server address is not valid."
            return false
        }
        let email = Self.cleanEmail(rawEmail)
        let code = rawCode.filter { $0.isNumber }
        guard code.count == 6 else {
            message = "Enter the 6-digit code from the email."
            return false
        }
        guard newPassword.count >= 8 else {
            message = "Use at least 8 characters for the new password."
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await api.confirmReset(email: email, code: code, newPassword: newPassword)
            await completeAuth(response, email: email)
            message = "Password changed. Other parent phones must sign in again."
            return true
        } catch is CancellationError {
            return false
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    /// Saves the token and child list from a verify, sign-in or reset answer,
    /// then loads the family so capacity and account state are fresh.
    private func completeAuth(_ response: AuthResponse, email: String) async {
        saveToken(response.token, expiresAt: response.expiresAt)
        if let list = response.children {
            children = list
        }
        childCount = children.count
        for child in children {
            seedSeenIfNeeded(child)
        }
        accountEmail = email
        defaults.set(email, forKey: Key.accountEmail)
        message = nil
        await registerPush()
        await refresh(silent: true)
    }

    /// Redeems a one-time extra-child code for this family. Returns the amount
    /// added, or the server's plain error text. A 401 ends the parent link.
    func redeemCode(_ rawCode: String) async -> (ok: Bool, added: Int, alreadyUsed: Bool, error: String?) {
        guard let api, let token else {
            return (false, 0, false, "Link this parent phone first.")
        }
        let code = rawCode.uppercased().filter { $0.isLetter || $0.isNumber }
        guard code.count == 16 else {
            return (false, 0, false, "Enter the 16-character extra-child code.")
        }
        do {
            let response = try await api.redeemCode(token: token, code: code)
            extraChildren = response.totalExtraChildren
            maxChildren = Self.baseChildLimit + extraChildren
            childCount = response.childCount
            saveCapacity()
            return (true, response.extraChildren, response.alreadyRedeemed ?? false, nil)
        } catch is CancellationError {
            return (false, 0, false, nil)
        } catch let error as ParentAPIError where error.status == 401 {
            disconnect()
            return (false, 0, false, "You were signed out. Sign in again with your email and password.")
        } catch {
            return (false, 0, false, error.localizedDescription)
        }
    }

    /// Removes every other parent phone from this family. This phone stays linked.
    @discardableResult
    func resetOtherParents() async -> Bool {
        guard let api, let token else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            let removed = try await api.resetOtherParents(token: token)
            message = removed == 0
                ? "No other parent phones were linked."
                : "Removed \(removed) other parent phone\(removed == 1 ? "" : "s"). This phone stays linked."
            return true
        } catch is CancellationError {
            return false
        } catch {
            handle(error)
            return false
        }
    }

    // MARK: - Invite another parent

    /// Invites another parent by email. They join this family by signing up
    /// with that email and typing the 6-digit code the server mails them.
    @discardableResult
    func inviteParent(email rawEmail: String) async -> (ok: Bool, error: String?) {
        guard let api, let token else {
            return (false, "Sign in with your parent account first.")
        }
        let email = Self.cleanEmail(rawEmail)
        guard email.contains("@"), email.contains("."), email.count <= 254 else {
            return (false, "Enter a valid email address.")
        }
        guard !isWorking else { return (false, nil) }
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await api.inviteParent(token: token, email: email)
            await loadInvites()
            return (true, nil)
        } catch is CancellationError {
            return (false, nil)
        } catch let error as ParentAPIError where error.status == 401 {
            handle(error)
            return (false, error.message)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    /// Loads pending invitations for other parents in this family.
    func loadInvites() async {
        guard let api, let token else { return }
        do {
            invites = try await api.familyInvites(token: token)
        } catch is CancellationError {
            return
        } catch let error as ParentAPIError where error.status == 401 {
            handle(error)
        } catch {
            // Keep the last list; invite errors show when sending.
        }
    }

    /// Takes back an invitation that has not been used yet.
    @discardableResult
    func revokeInvite(id: String) async -> (ok: Bool, error: String?) {
        guard let api, let token else {
            return (false, "Sign in with your parent account first.")
        }
        guard !isWorking else { return (false, nil) }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.revokeInvite(token: token, id: id)
            invites.removeAll { $0.id == id }
            return (true, nil)
        } catch is CancellationError {
            return (false, nil)
        } catch let error as ParentAPIError where error.status == 401 {
            handle(error)
            return (false, error.message)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    /// Saves this parent phone's alert choices. Changes show at once and go
    /// back to the old choice if the server cannot save them.
    func saveAlertFilters(_ filters: AlertFilters) async {
        let previous = alertFilters
        alertFilters = filters
        guard let api, let token else { return }
        do {
            alertFilters = try await api.saveAlertFilters(token: token, filters: filters)
        } catch is CancellationError {
            alertFilters = previous
        } catch {
            alertFilters = previous
            handle(error)
        }
    }

    /// Saves a copy of this child's settings on the server.
    @discardableResult
    func saveBackup(childId: String, name: String) async -> Bool {
        guard let api, let token else { return false }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await api.saveBackup(
                token: token,
                childId: childId,
                name: clean.isEmpty ? "Backup" : String(clean.prefix(40))
            )
            replace(childId) { $0.backups = response.backups }
            message = "Backup saved. Keep up to 5 copies."
            return true
        } catch is CancellationError {
            return false
        } catch {
            handle(error)
            return false
        }
    }

    /// Restores a saved copy of this child's settings.
    @discardableResult
    func restoreBackup(childId: String, backupId: String) async -> Bool {
        guard let api, let token else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await api.restoreBackup(token: token, childId: childId, backupId: backupId)
            replace(childId) { child in
                child.settings = response.settings
                child.backups = response.backups
            }
            message = "Backup restored. It applies when the child phone next syncs."
            return true
        } catch is CancellationError {
            return false
        } catch {
            handle(error)
            return false
        }
    }

    /// Deletes the family and every child record on the server.
    @discardableResult
    func deleteFamily() async -> Bool {
        guard let api, let token else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.deleteFamily(token: token)
            disconnect()
            message = "Family data deleted from the server."
            return true
        } catch is CancellationError {
            return false
        } catch {
            handle(error)
            return false
        }
    }

    // MARK: - Reading and writing

    /// Pulls the child list. A failed refresh never pops up an error while the
    /// last list is still shown: the server can be briefly busy while a change
    /// has already gone through. Only the first load shows the error.
    func refresh(silent: Bool = false) async {
        guard let api, let token else { return }
        if isRefreshing { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let response = try await api.children(token: token)
            if response.renewSoon == true {
                await rotateToken(api: api, token: token)
            }
            await markDeliveredPushesSeen()
            handleChildEvents(response.children)
            children = response.children
            extraChildren = max(0, response.extraChildren ?? 0)
            maxChildren = Self.baseChildLimit + extraChildren
            childCount = response.childCount ?? response.children.count
            let email = (response.accountEmail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            accountEmail = email.isEmpty ? nil : email
            if let accountEmail {
                defaults.set(accountEmail, forKey: Key.accountEmail)
            } else {
                defaults.removeObject(forKey: Key.accountEmail)
            }
            isOwner = response.isOwner == true
            defaults.set(isOwner, forKey: Key.isOwner)
            saveCapacity()
            if let filters = response.alertFilters {
                alertFilters = filters
            }
            isOffline = false
            saveCache()
            await loadInvites()
            // Keep this phone registered for remote push, so alerts arrive
            // while the app is closed as well as when it is open. Ask APNs
            // again in case the first request ran before the app was active.
            if !pushRegistered {
                ParentNotifier.requestAuthorization()
                await registerPush()
            }
            if let expiresAt = response.expiresAt {
                tokenExpiresAt = Date(timeIntervalSince1970: expiresAt / 1000)
                defaults.set(expiresAt, forKey: Key.tokenExpiresAt)
            }
        } catch is CancellationError {
            return
        } catch {
            if let apiError = error as? ParentAPIError, apiError.status == 401 {
                handle(error)
                return
            }
            isOffline = true
            if !silent, children.isEmpty {
                message = error.localizedDescription
            }
        }
    }

    /// Keeps the last child list on disk so the app can show it offline.
    private func saveCache() {
        if let data = try? JSONEncoder().encode(children) {
            defaults.set(data, forKey: Key.cachedChildren)
        }
    }

    /// Keeps the last known child capacity for offline launch.
    private func saveCapacity() {
        defaults.set(extraChildren, forKey: Key.cachedExtraChildren)
        defaults.set(maxChildren, forKey: Key.cachedMaxChildren)
    }

    /// Renews the parent token before it expires and registers push again with
    /// the new token.
    private func rotateToken(api: ParentAPI, token oldToken: String) async {
        do {
            let response = try await api.refreshToken(token: oldToken)
            saveToken(response.token, expiresAt: response.expiresAt)
            pushRegistered = false
            await registerPush()
        } catch {
            // Keep the current token; the next refresh tries again.
        }
    }

    // MARK: - Child alerts

    /// Every child event and open site request, newest first, for the alerts
    /// tab. Site requests live in their own list on the server, so they must be
    /// added here or they would never show in Alerts.
    var alerts: [ChildAlert] {
        (eventAlerts + openRequests).sorted { $0.event.at > $1.event.at }
    }

    private var eventAlerts: [ChildAlert] {
        children
            .flatMap { child in
                child.eventList.map { event in
                    ChildAlert(id: event.id, child: child, event: event)
                }
            }
    }

    /// Every open site request, newest first.
    var openRequests: [ChildAlert] {
        children
            .flatMap { child in
                child.openRequestList.map { request in
                    ChildAlert(id: request.id, child: child, event: requestEvent(request))
                }
            }
            .sorted { $0.event.at > $1.event.at }
    }

    private func requestEvent(_ request: ChildRequest) -> ChildEvent {
        ChildEvent(
            id: request.id,
            kind: "request",
            detail: "\(request.domain)\(request.note.map { " — \($0)" } ?? "")",
            at: request.at
        )
    }

    /// Checks a child request from the parent side: the request row shows as
    /// accepted and stays that way.
    func isAccepted(_ eventId: String) -> Bool {
        let ids = defaults.stringArray(forKey: Key.acceptedRequests) ?? []
        return ids.contains(eventId)
    }

    func acceptRequest(_ eventId: String) {
        var ids = defaults.stringArray(forKey: Key.acceptedRequests) ?? []
        guard !ids.contains(eventId) else { return }
        ids.append(eventId)
        defaults.set(Array(ids.suffix(60)), forKey: Key.acceptedRequests)
    }

    /// True when a child has an event this phone has not shown before.
    func hasUnseenEvents(_ child: ChildRecord) -> Bool {
        let viewed = Set(defaults.stringArray(forKey: Key.viewed(child.childId)) ?? [])
        let requestIds = child.openRequestList.map(\.id)
        return child.eventList.contains { !viewed.contains($0.id) } || requestIds.contains { !viewed.contains($0) }
    }

    /// Marks every event on every child as viewed, so the alerts badge clears.
    func markAllViewed() {
        for child in children {
            markViewed(childId: child.childId)
        }
    }

    func markViewed(childId: String) {
        guard let child = child(childId) else { return }
        store(child.eventList.map(\.id) + child.openRequestList.map(\.id), key: Key.viewed(childId))
    }

    /// First time this phone sees a child: record the events already there
    /// without raising a stack of old notifications.
    private func seedSeenIfNeeded(_ child: ChildRecord) {
        let key = Key.seen(child.childId)
        guard defaults.stringArray(forKey: key) == nil else { return }
        let ids = child.eventList.map(\.id) + child.openRequestList.map(\.id)
        store(ids, key: key)
        store(ids, key: Key.viewed(child.childId))
    }

    /// Raises one local notification for each event this phone has not seen.
    private func handleChildEvents(_ list: [ChildRecord]) {
        for child in list {
            let key = Key.seen(child.childId)
            guard let stored = defaults.stringArray(forKey: key) else {
                seedSeenIfNeeded(child)
                continue
            }
            let seen = Set(stored)
            // A site request is not an event on the server, so add it here to
            // raise a notification when it arrives while the app is open.
            let all = child.eventList + child.openRequestList.map(requestEvent)
            let fresh = all.filter { !seen.contains($0.id) }.sorted { $0.at < $1.at }
            guard !fresh.isEmpty else { continue }
            var updated = stored
            for event in fresh {
                if alertFilters.allows(event.kind) {
                    ParentNotifier.post(
                        title: "\(child.name): \(event.title)",
                        body: event.detail,
                        childId: child.childId,
                        eventId: event.id,
                        isRequest: event.kind == "request" || event.kind == "unlink"
                    )
                }
                updated.append(event.id)
            }
            store(updated, key: key)
        }
    }

    private func store(_ ids: [String], key: String) {
        // Keep only the newest 60 ids so the list never grows forever.
        let trimmed = Array(ids.suffix(60))
        defaults.set(trimmed, forKey: key)
    }

    /// Sends the full settings record for one child and stores the version the
    /// server returns. A 409 means another parent phone changed the settings
    /// first: the returned settings replace the local copy.
    @discardableResult
    func updateSettings(childId: String, settings: ChildSettings, quiet: Bool = false) async -> ChildSettings? {
        guard let api, let token else { return nil }
        isWorking = true
        defer { isWorking = false }
        do {
            let saved = try await api.updateSettings(token: token, childId: childId, settings: settings, quiet: quiet)
            replace(childId) { $0.settings = saved }
            message = nil
            return saved
        } catch let error as ParentAPIError where error.status == 409 {
            if let body = error.body,
               let fresh = try? JSONDecoder().decode(SettingsResponse.self, from: body) {
                replace(childId) { $0.settings = fresh.settings }
            }
            await refresh(silent: true)
            message = "These settings changed on another parent phone. The latest settings are shown now."
            return nil
        } catch is CancellationError {
            return nil
        } catch {
            handle(error)
            return nil
        }
    }

    /// Sets a new 6-digit parent PIN on the child phone. The child phone picks
    /// it up on its next sync.
    @discardableResult
    func setChildPin(childId: String, pin: String) async -> Bool {
        guard let api, let token else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.setChildPin(token: token, childId: childId, pin: pin)
            message = "PIN change sent. It applies when the child phone next syncs."
            return true
        } catch is CancellationError {
            return false
        } catch {
            handle(error)
            return false
        }
    }

    /// Allows or denies a site request from a child phone. Allowing also adds
    /// the site to the child's allow list on the server.
    @discardableResult
    func answerRequest(childId: String, requestId: String, allow: Bool, minutes: Double?) async -> Bool {
        guard let api, let token else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await api.answerRequest(
                token: token,
                childId: childId,
                requestId: requestId,
                allow: allow,
                minutes: minutes
            )
            replace(childId) { child in
                child.settings = response.settings
                var list = child.requests ?? []
                if let index = list.firstIndex(where: { $0.id == response.request.id }) {
                    list[index] = response.request
                } else {
                    list.insert(response.request, at: 0)
                }
                child.requests = list
            }
            message = nil
            return true
        } catch let error as ParentAPIError where error.status == 409 {
            await refresh(silent: true)
            message = "This request was already answered."
            return false
        } catch is CancellationError {
            return false
        } catch {
            handle(error)
            return false
        }
    }

    /// Applies the setting change a child asked for, when the request text
    /// names one the parent app can make. Returns nil when there is no known
    /// change to apply.
    /// Friendly name for a setting key the child can ask to change.
    static func changeLabel(_ key: String) -> String {
        switch key {
        case "adultFilter": return "Adult content filter"
        case "gamblingFilter": return "Gambling filter"
        case "skinMask": return "Skin filter"
        case "filterVpn": return "Filter VPN"
        case "safeSearch": return "Safe search"
        case "paused": return "Pause restrictions"
        case "scheduleOn": return "App schedule"
        case "scheduleStart": return "Schedule start"
        case "scheduleEnd": return "Schedule end"
        case "scheduleApps": return "Scheduled apps"
        case "dailyLimit": return "Daily screen time limit"
        case "quietOn": return "Quiet hours"
        case "quietStart": return "Quiet hours start"
        case "quietEnd": return "Quiet hours end"
        case "keepEssentials": return "Keep Phone and Messages usable"
        case "allowOtherVPN": return "Allow other VPNs"
        case "denyRemoval": return "Block Netlock removal"
        case "denyInstalls": return "Block app installs"
        case "parentOnly": return "Parent-only settings"
        default: return key
        }
    }

    static func clockText(_ minutes: Int) -> String {
        let value = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", value / 60, value % 60)
    }

    /// Text for the current value of a setting, for the before and after line.
    static func currentValueText(key: String, settings: ChildSettings) -> String? {
        switch key {
        case "adultFilter": return settings.adultFilter ? "On" : "Off"
        case "gamblingFilter": return settings.gamblingFilter ? "On" : "Off"
        case "skinMask": return settings.skinMask ? "On" : "Off"
        case "filterVpn": return settings.filterVpn ? "On" : "Off"
        case "safeSearch": return settings.safeSearch ? "On" : "Off"
        case "paused": return settings.paused ? "On" : "Off"
        case "scheduleOn": return settings.scheduleOn ? "On" : "Off"
        case "scheduleStart": return clockText(settings.scheduleStart)
        case "scheduleEnd": return clockText(settings.scheduleEnd)
        case "dailyLimit": return "\(settings.dailyLimit) min"
        case "quietOn": return settings.quietOn ? "On" : "Off"
        case "quietStart": return clockText(settings.quietStart)
        case "quietEnd": return clockText(settings.quietEnd)
        case "keepEssentials": return settings.keepEssentials ? "On" : "Off"
        case "allowOtherVPN": return settings.allowOtherVPN ? "On" : "Off"
        case "denyRemoval": return settings.denyRemoval ? "On" : "Off"
        case "denyInstalls": return settings.denyInstalls ? "On" : "Off"
        case "parentOnly": return settings.parentOnly ? "On" : "Off"
        default: return nil
        }
    }

    /// Text for the new value a structured change asks for.
    static func newValueText(_ change: ChildChange) -> String {
        switch change.key {
        case "scheduleStart", "scheduleEnd", "quietStart", "quietEnd":
            if let value = change.value.numberValue { return clockText(Int(value)) }
        case "dailyLimit":
            if let value = change.value.numberValue { return "\(Int(value)) min" }
        default:
            break
        }
        return change.value.displayText
    }

    /// Applies a structured change to settings. Returns false for a key this
    /// build does not know.
    static func apply(change: ChildChange, to settings: inout ChildSettings) -> Bool {
        let flag = change.value.boolValue
        let number = change.value.numberValue
        switch change.key {
        case "adultFilter":
            guard let flag else { return false }
            settings.adultFilter = flag
        case "gamblingFilter":
            guard let flag else { return false }
            settings.gamblingFilter = flag
        case "skinMask":
            guard let flag else { return false }
            settings.skinMask = flag
        case "filterVpn":
            guard let flag else { return false }
            settings.filterVpn = flag
        case "safeSearch":
            guard let flag else { return false }
            settings.safeSearch = flag
        case "paused":
            guard let flag else { return false }
            settings.paused = flag
        case "scheduleOn":
            guard let flag else { return false }
            settings.scheduleOn = flag
        case "scheduleStart":
            guard let number else { return false }
            settings.scheduleStart = min(max(Int(number), 0), 1439)
        case "scheduleEnd":
            guard let number else { return false }
            settings.scheduleEnd = min(max(Int(number), 0), 1439)
        case "dailyLimit":
            guard let number else { return false }
            settings.dailyLimit = min(max(Int(number), 0), 12 * 60)
        case "quietOn":
            guard let flag else { return false }
            settings.quietOn = flag
        case "quietStart":
            guard let number else { return false }
            settings.quietStart = min(max(Int(number), 0), 1439)
        case "quietEnd":
            guard let number else { return false }
            settings.quietEnd = min(max(Int(number), 0), 1439)
        case "keepEssentials":
            guard let flag else { return false }
            settings.keepEssentials = flag
        case "allowOtherVPN":
            guard let flag else { return false }
            settings.allowOtherVPN = flag
        case "denyRemoval":
            guard let flag else { return false }
            settings.denyRemoval = flag
        case "denyInstalls":
            guard let flag else { return false }
            settings.denyInstalls = flag
        case "parentOnly":
            guard let flag else { return false }
            settings.parentOnly = flag
        default:
            return false
        }
        return true
    }

    /// The setting change a request asks for. A structured change from the
    /// server wins; older requests fall back to the text of the detail.
    static func requestedChange(detail: String, change: ChildChange? = nil) -> ((inout ChildSettings) -> Void)? {
        if let change {
            var probe = ChildSettings.defaults
            if apply(change: change, to: &probe) {
                return { settings in _ = apply(change: change, to: &settings) }
            }
        }
        let text = detail.lowercased()
        if text.contains("turn off adult content") { return { $0.adultFilter = false } }
        if text.contains("turn off gambling") { return { $0.gamblingFilter = false } }
        if text.contains("turn on gambling") { return { $0.gamblingFilter = true } }
        if text.contains("turn off the skin filter") { return { $0.skinMask = false } }
        if text.contains("turn off the filter vpn") { return { $0.filterVpn = false } }
        if text.contains("allow other vpns") { return { $0.allowOtherVPN.toggle() } }
        if text.contains("pause restrictions") { return { $0.paused = true } }
        if text.contains("turn off the schedule") { return { $0.scheduleOn = false } }
        if text.contains("turn off the daily limit") { return { $0.dailyLimit = 0 } }
        if text.contains("turn off quiet hours") || text.contains("turn off bedtime") { return { $0.quietOn = false } }
        if text.contains("allow new app installs") { return { $0.denyInstalls = false } }
        if text.contains("allow netlock to be deleted") { return { $0.denyRemoval = false } }
        return nil
    }

    /// True when Accept can apply a setting change for this event.
    static func hasRequestedChange(_ event: ChildEvent) -> Bool {
        requestedChange(detail: event.detail, change: event.change) != nil
    }

    /// Accepts or declines a change request the child phone sent as an event.
    /// Accepting also applies the matching setting change when one is known.
    @discardableResult
    func answerEventRequest(childId: String, eventId: String, allow: Bool) async -> Bool {
        guard let api, let token else { return false }
        guard let child = child(childId),
              let event = child.eventList.first(where: { $0.id == eventId })
        else {
            message = "That request is not on this phone any more."
            return false
        }
        if allow, let change = Self.requestedChange(detail: event.detail, change: event.change) {
            var settings = child.settings
            change(&settings)
            guard await updateSettings(childId: childId, settings: settings, quiet: true) != nil else { return false }
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let answered = try await api.answerEventRequest(
                token: token,
                childId: childId,
                eventId: eventId,
                allow: allow
            )
            replace(childId) { child in
                var list = child.events ?? []
                if let index = list.firstIndex(where: { $0.id == eventId }) {
                    list[index] = answered
                }
                child.events = list
            }
            message = nil
            return true
        } catch let error as ParentAPIError where error.status == 409 {
            await refresh(silent: true)
            message = "This request was already answered."
            return false
        } catch is CancellationError {
            return false
        } catch {
            handle(error)
            return false
        }
    }

    @discardableResult
    func rename(childId: String, name: String) async -> Bool {
        guard let api, let token else { return false }
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            message = "Enter a name for this child."
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let saved = try await api.rename(token: token, childId: childId, name: cleaned)
            replace(childId) { $0.name = saved }
            message = nil
            return true
        } catch is CancellationError {
            return false
        } catch {
            handle(error)
            return false
        }
    }

    @discardableResult
    func unlink(childId: String) async -> Bool {
        guard let api, let token else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.unlink(token: token, childId: childId)
            children.removeAll { $0.childId == childId }
            childCount = max(0, min(childCount, children.count))
            message = nil
            return true
        } catch is CancellationError {
            return false
        } catch {
            handle(error)
            return false
        }
    }

    // MARK: - Helpers

    private func replace(_ childId: String, _ change: (inout ChildRecord) -> Void) {
        guard let index = children.firstIndex(where: { $0.childId == childId }) else { return }
        change(&children[index])
        saveCache()
    }

    private func handle(_ error: Error) {
        if let apiError = error as? ParentAPIError, apiError.status == 401 {
            disconnect()
            message = "You were signed out. Sign in again with your email and password."
            return
        }
        message = error.localizedDescription
    }
}
