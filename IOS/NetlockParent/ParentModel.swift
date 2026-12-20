import Foundation
import Observation
import UIKit

/// One alert row: an event with the child it came from.
struct ChildAlert: Identifiable, Equatable {
    let id: String
    let child: ChildRecord
    let event: ChildEvent
}

/// An invite code for a second parent phone.
struct ParentInvite: Equatable {
    let code: String
    let expiresAt: Date
}

/// State for the parent app: the parent token and the list of linked
/// children. Everything shown comes from the server; the token lives in the
/// Keychain and never leaves the phone except in the Authorization header.
@MainActor
@Observable
final class ParentModel {
    /// The public family server. Override with the FamilyServerURL Info.plist key.
    static let serverURL = "https://netlock.jcalv.workers.dev"

    private enum Key {
        static let token = "parentToken"
        static let tokenAccount = "parentToken"
        static let tokenExpiresAt = "parentTokenExpiresAt"
        static let acceptedRequests = "acceptedRequests"
        static func seen(_ childId: String) -> String { "seenEvents.\(childId)" }
        static func viewed(_ childId: String) -> String { "viewedEvents.\(childId)" }
    }

    private let defaults = UserDefaults.standard

    /// The family server address: the Info.plist override when set, else the default.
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
    var message: String?

    init() {
        // Move a token from an older build out of UserDefaults into the Keychain.
        if let stored = ParentKeychain.string(for: Key.tokenAccount) {
            token = stored
        } else if let legacy = defaults.string(forKey: Key.token) {
            ParentKeychain.set(legacy, for: Key.tokenAccount)
            defaults.removeObject(forKey: Key.token)
            token = legacy
        }
        if let stamp = defaults.object(forKey: Key.tokenExpiresAt) as? Double {
            tokenExpiresAt = Date(timeIntervalSince1970: stamp / 1000)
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

    func child(_ id: String) -> ChildRecord? {
        children.first { $0.childId == id }
    }

    /// Forgets this parent phone locally. Children stay linked on the server
    /// until they are unlinked from the child phone or paired again.
    func disconnect() {
        token = nil
        tokenExpiresAt = nil
        children = []
        pushRegistered = false
        ParentKeychain.set(nil, for: Key.tokenAccount)
        defaults.removeObject(forKey: Key.token)
        defaults.removeObject(forKey: Key.tokenExpiresAt)
    }

    /// Ends this phone's server link and removes its push device, then forgets
    /// the token locally.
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
        defaults.removeObject(forKey: Key.token)
        if let expiresAt {
            tokenExpiresAt = Date(timeIntervalSince1970: expiresAt / 1000)
            defaults.set(expiresAt, forKey: Key.tokenExpiresAt)
        }
    }

    // MARK: - Push

    /// Sends this phone's APNs token to the family server. Best effort: push is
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
        guard let child = child(childId) else { return }
        let key = Key.seen(childId)
        var ids = defaults.stringArray(forKey: key) ?? []
        if !ids.contains(eventId) {
            ids.append(eventId)
            store(ids, key: key)
        }
    }

    // MARK: - Pairing

    /// Claims a code shown on a child phone. The first claim creates the family
    /// and returns a token; later claims add more children to the same family.
    func claim(code: String, parentName: String) async -> Bool {
        guard let api else {
            message = "The family server address is not valid."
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
                parentName: name.isEmpty ? UIDevice.current.name : name,
                token: token
            )
            saveToken(response.token, expiresAt: response.expiresAt)
            if let list = response.children {
                children = list
            }
            if let child = response.child, !children.contains(where: { $0.childId == child.childId }) {
                children.append(child)
            }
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

    /// Joins an existing family with an invite code from another parent phone.
    func join(code: String, parentName: String) async -> Bool {
        guard let api else {
            message = "The family server address is not valid."
            return false
        }
        let cleaned = code.uppercased().filter { $0.isLetter || $0.isNumber }
        guard cleaned.count == 8 else {
            message = "Enter the 8-character invite code shown on the parent phone."
            return false
        }
        let name = parentName.trimmingCharacters(in: .whitespacesAndNewlines)
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await api.join(code: cleaned, parentName: name.isEmpty ? UIDevice.current.name : name)
            saveToken(response.token, expiresAt: response.expiresAt)
            if let list = response.children {
                children = list
            }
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

    /// Makes a 10-minute invite code for a second parent phone.
    func createInvite() async -> ParentInvite? {
        guard let api, let token else { return nil }
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await api.invite(token: token)
            message = nil
            return ParentInvite(
                code: response.code,
                expiresAt: Date().addingTimeInterval(TimeInterval(response.expiresIn))
            )
        } catch is CancellationError {
            return nil
        } catch {
            handle(error)
            return nil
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
            handleChildEvents(response.children)
            children = response.children
            // Keep this phone registered for remote push, so alerts arrive
            // while the app is closed as well as when it is open.
            if !pushRegistered {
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
            if !silent, children.isEmpty {
                message = error.localizedDescription
            }
        }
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
                ParentNotifier.post(
                    title: "\(child.name): \(event.title)",
                    body: event.detail,
                    childId: child.childId,
                    eventId: event.id,
                    isRequest: event.kind == "request" || event.kind == "unlink"
                )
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
    func updateSettings(childId: String, settings: ChildSettings) async -> ChildSettings? {
        guard let api, let token else { return nil }
        isWorking = true
        defer { isWorking = false }
        do {
            let saved = try await api.updateSettings(token: token, childId: childId, settings: settings)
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
    }

    private func handle(_ error: Error) {
        if let apiError = error as? ParentAPIError, apiError.status == 401 {
            disconnect()
            message = "The parent link expired. Add a child again to get a new link."
            return
        }
        message = error.localizedDescription
    }
}
