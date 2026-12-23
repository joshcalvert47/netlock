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
    /// The public server. Override with the FamilyServerURL Info.plist key.
    static let serverURL = "https://netlock.jcalv.workers.dev"

    private enum Key {
        static let token = "parentToken"
        static let tokenAccount = "parentToken"
        static let tokenExpiresAt = "parentTokenExpiresAt"
        static let acceptedRequests = "acceptedRequests"
        static let cachedChildren = "cachedChildren"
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
    /// True when the admin login is on for this family. The child cap is off,
    /// or follows adminChildLimit when a custom limit is set.
    private(set) var adminUnlocked = false
    private(set) var adminChildLimit: Int?
    private(set) var adminMaxChildren: Int?
    private(set) var adminLog: [ParentAdminLogEntry] = []
    /// Alert types this parent phone wants to receive. Saved on the server too.
    private(set) var alertFilters = AlertFilters.defaults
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
        // Show the last known children at once when the app opens offline.
        if token != nil,
           let data = defaults.data(forKey: Key.cachedChildren),
           let cached = try? JSONDecoder().decode([ChildRecord].self, from: data) {
            children = cached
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
        isOffline = false
        adminUnlocked = false
        adminChildLimit = nil
        adminMaxChildren = nil
        adminLog = []
        alertFilters = .defaults
        ParentKeychain.set(nil, for: Key.tokenAccount)
        defaults.removeObject(forKey: Key.token)
        defaults.removeObject(forKey: Key.tokenExpiresAt)
        defaults.removeObject(forKey: Key.cachedChildren)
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
            message = "The server address is not valid."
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
            message = "The server address is not valid."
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
            let response = try await api.join(code: cleaned, parentName: name.isEmpty ? FamilyLinkController.deviceName : name)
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

    private func applyAdmin(_ response: AdminFamilyResponse) {
        adminUnlocked = response.admin
        adminChildLimit = response.childLimit
        adminMaxChildren = response.maxChildren
        adminLog = response.adminLog ?? []
    }

    /// Turns on admin access for this family after the server checks the
    /// password. A nil limit means unlimited children; a number sets a custom
    /// limit between 1 and 100. The password is never stored on the phone.
    @discardableResult
    func unlockAdmin(password: String, childLimit: Int? = nil) async -> Bool {
        guard let api, let token else {
            message = "Link this parent phone first."
            return false
        }
        guard !password.isEmpty else {
            message = "Enter the admin password."
            return false
        }
        if let childLimit, !(1...100).contains(childLimit) {
            message = "Enter a child limit from 1 to 100, or leave it blank for unlimited."
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await api.unlockAdmin(token: token, password: password, childLimit: childLimit)
            applyAdmin(response)
            if let limit = response.childLimit {
                message = "Admin access on. This family can add up to \(limit) children."
            } else {
                message = "Admin access on. This family can add unlimited children."
            }
            return true
        } catch is CancellationError {
            return false
        } catch {
            handle(error)
            return false
        }
    }

    /// Turns admin access off again. Existing children stay linked.
    @discardableResult
    func lockAdmin() async -> Bool {
        guard let api, let token else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await api.lockAdmin(token: token)
            applyAdmin(response)
            message = "Admin access is off. The family limit is 10 children again."
            return true
        } catch is CancellationError {
            return false
        } catch {
            handle(error)
            return false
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
            handleChildEvents(response.children)
            children = response.children
            adminUnlocked = response.admin == true
            adminChildLimit = response.childLimit
            adminMaxChildren = response.maxChildren
            adminLog = response.adminLog ?? []
            if let filters = response.alertFilters {
                alertFilters = filters
            }
            isOffline = false
            saveCache()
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
            message = "The parent link expired. Add a child again to get a new link."
            return
        }
        message = error.localizedDescription
    }
}
