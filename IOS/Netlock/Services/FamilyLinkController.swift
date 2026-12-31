import Foundation
import Observation
import Security
import UIKit

/// A site a parent allowed, with an optional end time. `until` nil means
/// always. The JSON form uses milliseconds since 1970, the same as the Worker.
struct AllowedSite: Codable, Equatable, Identifiable {
    var domain: String
    var until: Date?

    var id: String { domain + "|" + String(until?.timeIntervalSince1970 ?? 0) }

    enum CodingKeys: String, CodingKey {
        case domain
        case until
    }

    init(domain: String, until: Date?) {
        self.domain = domain
        self.until = until
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        domain = try container.decode(String.self, forKey: .domain)
        if let ms = try container.decodeIfPresent(Double.self, forKey: .until) {
            until = Date(timeIntervalSince1970: ms / 1000)
        } else {
            until = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(domain, forKey: .domain)
        if let until {
            try container.encode(until.timeIntervalSince1970 * 1000, forKey: .until)
        } else {
            try container.encodeNil(forKey: .until)
        }
    }
}

/// One app with a daily time limit, chosen by the parent.
struct AppLimit: Codable, Equatable, Hashable, Identifiable {
    let id: String
    var minutes: Int
}

/// One extra schedule window set by a parent. It uses the same scheduled apps
/// as the main schedule, with its own label and time range.
struct FamilyExtraSchedule: Codable, Equatable, Identifiable {
    let id: String
    var label: String
    var on: Bool
    var start: Int
    var end: Int

    init(id: String, label: String, on: Bool, start: Int, end: Int) {
        self.id = id
        self.label = label
        self.on = on
        self.start = start
        self.end = end
    }

    init(shared item: NetlockShared.ExtraScheduleData) {
        self.init(id: item.id, label: item.label, on: item.on, start: item.start, end: item.end)
    }

    var shared: NetlockShared.ExtraScheduleData {
        NetlockShared.ExtraScheduleData(id: id, label: label, on: on, start: start, end: end)
    }
}

/// The settings a parent phone can change. The same shape as the Worker's
/// `child:{id}:settings` record.
struct FamilySettings: Codable, Equatable {
    var adultFilter: Bool
    var gamblingFilter: Bool
    var skinMask: Bool
    var filterVpn: Bool
    var safeSearch: Bool
    var sites: [String]
    var allow: [AllowedSite]
    var keywords: [String]
    var blockedApps: [String]
    var appsLocked: Bool
    var appLimits: [AppLimit]
    var scheduleOn: Bool
    var scheduleStart: Int
    var scheduleEnd: Int
    var scheduleApps: [String]
    var extraSchedules: [FamilyExtraSchedule]
    var quietOn: Bool
    var quietStart: Int
    var quietEnd: Int
    var paused: Bool
    var dailyLimit: Int
    var keepEssentials: Bool
    var allowOtherVPN: Bool
    var denyRemoval: Bool
    var denyInstalls: Bool
    var parentOnly: Bool
    var version: Int
    var updatedAt: Double?

    init(
        adultFilter: Bool,
        gamblingFilter: Bool = true,
        skinMask: Bool,
        filterVpn: Bool,
        safeSearch: Bool,
        sites: [String],
        allow: [AllowedSite],
        keywords: [String],
        blockedApps: [String],
        appsLocked: Bool,
        appLimits: [AppLimit],
        scheduleOn: Bool,
        scheduleStart: Int,
        scheduleEnd: Int,
        scheduleApps: [String],
        extraSchedules: [FamilyExtraSchedule] = [],
        quietOn: Bool,
        quietStart: Int,
        quietEnd: Int,
        paused: Bool,
        dailyLimit: Int,
        keepEssentials: Bool,
        allowOtherVPN: Bool,
        denyRemoval: Bool,
        denyInstalls: Bool,
        parentOnly: Bool,
        version: Int,
        updatedAt: Double?
    ) {
        self.adultFilter = adultFilter
        self.gamblingFilter = gamblingFilter
        self.skinMask = skinMask
        self.filterVpn = filterVpn
        self.safeSearch = safeSearch
        self.sites = sites
        self.allow = allow
        self.keywords = keywords
        self.blockedApps = blockedApps
        self.appsLocked = appsLocked
        self.appLimits = appLimits
        self.scheduleOn = scheduleOn
        self.scheduleStart = scheduleStart
        self.scheduleEnd = scheduleEnd
        self.scheduleApps = scheduleApps
        self.extraSchedules = extraSchedules
        self.quietOn = quietOn
        self.quietStart = quietStart
        self.quietEnd = quietEnd
        self.paused = paused
        self.dailyLimit = dailyLimit
        self.keepEssentials = keepEssentials
        self.allowOtherVPN = allowOtherVPN
        self.denyRemoval = denyRemoval
        self.denyInstalls = denyInstalls
        self.parentOnly = parentOnly
        self.version = version
        self.updatedAt = updatedAt
    }

    /// Older server records may miss the newer fields, so decode with the same
    /// defaults the server uses.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        adultFilter = try c.decodeIfPresent(Bool.self, forKey: .adultFilter) ?? true
        gamblingFilter = try c.decodeIfPresent(Bool.self, forKey: .gamblingFilter) ?? true
        skinMask = try c.decodeIfPresent(Bool.self, forKey: .skinMask) ?? true
        filterVpn = try c.decodeIfPresent(Bool.self, forKey: .filterVpn) ?? true
        safeSearch = try c.decodeIfPresent(Bool.self, forKey: .safeSearch) ?? true
        sites = try c.decodeIfPresent([String].self, forKey: .sites) ?? []
        allow = try c.decodeIfPresent([AllowedSite].self, forKey: .allow) ?? []
        keywords = try c.decodeIfPresent([String].self, forKey: .keywords) ?? []
        blockedApps = try c.decodeIfPresent([String].self, forKey: .blockedApps) ?? []
        appsLocked = try c.decodeIfPresent(Bool.self, forKey: .appsLocked) ?? false
        appLimits = try c.decodeIfPresent([AppLimit].self, forKey: .appLimits) ?? []
        scheduleOn = try c.decodeIfPresent(Bool.self, forKey: .scheduleOn) ?? false
        scheduleStart = try c.decodeIfPresent(Int.self, forKey: .scheduleStart) ?? 21 * 60
        scheduleEnd = try c.decodeIfPresent(Int.self, forKey: .scheduleEnd) ?? 7 * 60
        scheduleApps = try c.decodeIfPresent([String].self, forKey: .scheduleApps) ?? []
        extraSchedules = try c.decodeIfPresent([FamilyExtraSchedule].self, forKey: .extraSchedules) ?? []
        quietOn = try c.decodeIfPresent(Bool.self, forKey: .quietOn) ?? false
        quietStart = try c.decodeIfPresent(Int.self, forKey: .quietStart) ?? 21 * 60
        quietEnd = try c.decodeIfPresent(Int.self, forKey: .quietEnd) ?? 7 * 60
        paused = try c.decodeIfPresent(Bool.self, forKey: .paused) ?? false
        dailyLimit = try c.decodeIfPresent(Int.self, forKey: .dailyLimit) ?? 0
        keepEssentials = try c.decodeIfPresent(Bool.self, forKey: .keepEssentials) ?? true
        allowOtherVPN = try c.decodeIfPresent(Bool.self, forKey: .allowOtherVPN) ?? false
        denyRemoval = try c.decodeIfPresent(Bool.self, forKey: .denyRemoval) ?? true
        denyInstalls = try c.decodeIfPresent(Bool.self, forKey: .denyInstalls) ?? true
        parentOnly = try c.decodeIfPresent(Bool.self, forKey: .parentOnly) ?? false
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        updatedAt = try c.decodeIfPresent(Double.self, forKey: .updatedAt)
    }
}

/// A site the child asked a parent for. Matches the Worker's request record.
struct ChildSiteRequest: Codable, Equatable, Identifiable {
    let id: String
    let domain: String
    let note: String?
    var state: String
    let at: Double
    let decidedAt: Double?
    let until: Double?

    var isOpen: Bool { state == "open" }

    var stateText: String {
        switch state {
        case "allowed":
            if let until {
                let date = Date(timeIntervalSince1970: until / 1000)
                return date > .now ? "Allowed until \(date.formatted(date: .abbreviated, time: .shortened))" : "Allowed (expired)"
            }
            return "Allowed always"
        case "denied":
            return "Not allowed"
        default:
            return "Waiting for a parent"
        }
    }
}

private struct FamilyPairStart: Codable {
    let childId: String
    let secret: String
    let code: String
    let expiresIn: Int
}

private struct FamilySyncResponse: Codable {
    let linked: Bool
    let name: String?
    let parentName: String?
    let linkedAt: Double?
    let settings: FamilySettings
    let settingsVersion: Int
    let requests: [ChildSiteRequest]?
    let pendingPin: String?
    let serverTime: Double?
}

private struct FamilyRequestResponse: Codable {
    let request: ChildSiteRequest
}

private struct FamilyStatusPayload: Codable {
    let running: Bool
    let paused: Bool
    let revoked: Bool
    let pinSet: Bool
    let queries: Int
    let blocked: Int
    let screenMinutes: Int
    let canary: String
    let appVersion: String
    let deviceName: String
    let deviceModel: String
}

private struct FamilyErrorBody: Codable {
    let error: String?
}

struct FamilyAPIError: LocalizedError {
    let status: Int
    let message: String
    var errorDescription: String? { message }
}

/// The child link credentials kept in the keychain instead of UserDefaults.
/// Both items are `WhenUnlockedThisDeviceOnly`, so they never leave the phone
/// through a backup.
enum FamilyKeychain {
    private static let service = "com.joshc.Netlock.familyLink"
    private static let childIdAccount = "childId"
    private static let secretAccount = "secret"

    static func read(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let text = String(data: data, encoding: .utf8),
              !text.isEmpty
        else { return nil }
        return text
    }

    static func write(_ text: String, account: String) {
        let data = Data(text.utf8)
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        var attributes = base
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func readChildId() -> String? { read(childIdAccount) }
    static func readSecret() -> String? { read(secretAccount) }
    static func writeChildId(_ value: String) { write(value, account: childIdAccount) }
    static func writeSecret(_ value: String) { write(value, account: secretAccount) }
    static func deleteAll() {
        delete(childIdAccount)
        delete(secretAccount)
    }
}

/// Links this child phone to a parent phone through the family Worker.
///
/// The child phone keeps `childId` and `secret` on the device and never sends
/// them to the parent. The parent only types the 8-character code. Settings
/// flow one way (parent to child); status flows the other way (child to
/// parent). Nothing here stops the filter: when the server is unreachable the
/// phone keeps filtering with its last settings.
@MainActor
@Observable
final class FamilyLinkController {
    static let shared = FamilyLinkController()

    /// The public server. It is the same for every family. An
    /// Info.plist key `FamilyServerURL` can point at a different Worker.
    static let serverURL = "https://netlock.jcalv.workers.dev"

    private enum Key {
        static let childId = "familyChildId"
        static let secret = "familySecret"
        static let linked = "familyLinked"
        static let parentName = "familyParentName"
        static let phoneName = "familyPhoneName"
        static let appliedVersion = "familyAppliedVersion"
        static let code = "familyLinkCode"
        static let codeExpiresAt = "familyLinkCodeExpiresAt"
        static let sentApps = "familySentInstalledApps"
        static let pushToken = "familyPushToken"
        static let pushSent = "familyPushSent"
    }

    private let defaults = UserDefaults.standard

    /// The server address: the Info.plist override when set, else the
    /// public Worker.
    var workerURL: String {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "FamilyServerURL") as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return Self.serverURL
    }

    private(set) var childId: String?
    private(set) var secret: String?
    private(set) var linked = false
    private(set) var parentName: String?
    /// The name the parent phone shows for this phone. Empty means the name
    /// set in Settings, or the model name when iOS hides it.
    private(set) var phoneName: String
    /// The 8-character code while waiting for a parent to claim this phone.
    private(set) var linkCode: String?
    private(set) var codeExpiresAt: Date?
    private(set) var lastSyncAt: Date?
    /// Short line shown in the family link sheet after a parent change lands.
    private(set) var lastSyncMessage: String?
    private(set) var lastError: String?
    /// Sites this phone asked a parent for, newest first.
    private(set) var requests: [ChildSiteRequest] = []

    /// True while a sync was started by a push, so the sync does not raise a
    /// second local notification for the same change.
    private var suppressLocalSyncNote = false
    private(set) var isSyncing = false
    private(set) var isPairing = false
    private(set) var isRequesting = false
    private(set) var isAskingMoreTime = false

    private var appliedVersion = 0
    private var lastTickAt: Date?
    private var lastStatusAt: Date?
    private var pollTask: Task<Void, Never>?
    private(set) var pushToken: String?
    /// The model that tick() should refresh after a push. Set by the app.
    private weak var attachedModel: ProtectionModel?

    /// Lets a push find the running model without a global.
    func attach(_ model: ProtectionModel) {
        attachedModel = model
    }

    private init() {
        childId = FamilyKeychain.readChildId()
        secret = FamilyKeychain.readSecret()
        linked = defaults.bool(forKey: Key.linked)
        parentName = defaults.string(forKey: Key.parentName)
        phoneName = defaults.string(forKey: Key.phoneName) ?? ""
        migrateCredentialsToKeychain()
        childId = FamilyKeychain.readChildId()
        secret = FamilyKeychain.readSecret()
        appliedVersion = defaults.integer(forKey: Key.appliedVersion)
        linkCode = defaults.string(forKey: Key.code)
        pushToken = defaults.string(forKey: Key.pushToken)
        if let stamp = defaults.object(forKey: Key.codeExpiresAt) as? Date {
            codeExpiresAt = stamp
        }
        if let expiry = codeExpiresAt, expiry <= .now, !linked {
            clearCredentials()
        }
    }

    /// Older builds kept the secret in UserDefaults. Move it to the keychain
    /// once and delete the old copy.
    private func migrateCredentialsToKeychain() {
        if FamilyKeychain.readChildId() == nil, let old = defaults.string(forKey: Key.childId), !old.isEmpty {
            FamilyKeychain.writeChildId(old)
        }
        if FamilyKeychain.readSecret() == nil, let old = defaults.string(forKey: Key.secret), !old.isEmpty {
            FamilyKeychain.writeSecret(old)
        }
        defaults.removeObject(forKey: Key.childId)
        defaults.removeObject(forKey: Key.secret)
    }

    // MARK: - Derived state

    var hasServer: Bool {
        URL(string: workerURL)?.host != nil
    }

    var hasCredentials: Bool {
        childId != nil && secret != nil
    }

    /// True while this phone has a link record on the server (linked or
    /// waiting for the parent to enter the code).
    var isConfigured: Bool {
        hasServer && hasCredentials
    }

    var openRequestCount: Int {
        requests.filter(\.isOpen).count
    }

    var codeSecondsLeft: Int {
        guard let codeExpiresAt else { return 0 }
        return max(0, Int(codeExpiresAt.timeIntervalSinceNow.rounded(.up)))
    }

    var codeCountdown: String {
        let seconds = codeSecondsLeft
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: - Pairing

    /// Asks the server for a code and starts polling until a parent claims it.
    func beginPairing(model: ProtectionModel) async {
        guard hasServer else {
            lastError = "The server address is not valid."
            return
        }
        guard !isPairing else { return }
        isPairing = true
        lastError = nil
        defer { isPairing = false }

        let deviceName = Self.deviceName
        // Send the settings this phone has now, so the parent sees the real
        // state on the first link instead of blank defaults.
        let current = FamilySettings(
            adultFilter: model.adultFilterOn,
            gamblingFilter: model.gamblingFilterOn,
            skinMask: model.skinFilterOn,
            filterVpn: model.filterVpnOn,
            safeSearch: true,
            sites: model.blockedDomains,
            allow: model.allowedSites,
            keywords: model.userKeywords,
            blockedApps: model.parentBlockedApps,
            appsLocked: model.appsShielded,
            appLimits: model.parentAppLimits,
            scheduleOn: model.limitScheduleOn,
            scheduleStart: model.limitScheduleStart,
            scheduleEnd: model.limitScheduleEnd,
            scheduleApps: model.parentScheduleApps,
            extraSchedules: model.extraSchedules,
            quietOn: model.bedtimeOn,
            quietStart: model.bedtimeStart,
            quietEnd: model.bedtimeEnd,
            paused: model.restrictionsPaused,
            dailyLimit: model.dailyLimitMinutes,
            keepEssentials: model.keepEssentialsOn,
            allowOtherVPN: model.allowOtherVPN,
            denyRemoval: model.appRemovalBlocked,
            denyInstalls: model.appInstallsBlocked,
            parentOnly: model.parentOnlySettings,
            version: 0,
            updatedAt: nil
        )
        var body: [String: Any] = [
            "name": deviceName.isEmpty ? "My iPhone" : deviceName,
            "deviceName": deviceName,
            "platform": "ios",
            "model": Self.deviceModel,
        ]
        if let encoded = try? JSONEncoder().encode(current),
           let object = try? JSONSerialization.jsonObject(with: encoded) as? [String: Any] {
            body["settings"] = object
        }
        do {
            let data = try await send("POST", "/pair/start", body: body)
            let start = try JSONDecoder().decode(FamilyPairStart.self, from: data)
            childId = start.childId
            secret = start.secret
            linked = false
            parentName = nil
            appliedVersion = 0
            requests = []
            linkCode = start.code
            codeExpiresAt = Date().addingTimeInterval(TimeInterval(start.expiresIn))
            persistCredentials()
            defaults.set(start.code, forKey: Key.code)
            defaults.set(codeExpiresAt, forKey: Key.codeExpiresAt)
            defaults.removeObject(forKey: Key.sentApps)
            startPolling(model: model)
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Stops waiting for a parent and removes the unused link record.
    func cancelPairing() {
        pollTask?.cancel()
        pollTask = nil
        if !linked {
            clearCredentials()
        }
        linkCode = nil
        codeExpiresAt = nil
        defaults.removeObject(forKey: Key.code)
        defaults.removeObject(forKey: Key.codeExpiresAt)
    }

    private func startPolling(model: ProtectionModel) {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, !Task.isCancelled else { return }
                if await self.pollOnce(model: model) { return }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// One poll while waiting for a parent to claim the code. Returns true when
    /// polling should stop.
    private func pollOnce(model: ProtectionModel) async -> Bool {
        guard hasCredentials else { return true }
        if let expiry = codeExpiresAt, expiry <= .now {
            lastError = "The code expired. Tap Link to a Parent to get a new one."
            cancelPairing()
            return true
        }
        do {
            let data = try await send("GET", "/sync")
            let response = try JSONDecoder().decode(FamilySyncResponse.self, from: data)
            requests = response.requests ?? []
            if response.linked {
                linked = true
                parentName = response.parentName
                defaults.set(true, forKey: Key.linked)
                defaults.set(parentName, forKey: Key.parentName)
                linkCode = nil
                codeExpiresAt = nil
                defaults.removeObject(forKey: Key.code)
                defaults.removeObject(forKey: Key.codeExpiresAt)
                lastError = nil
                lastSyncAt = .now
                lastSyncMessage = "Linked and synced with parent"
                await apply(response.settings, to: model)
                appliedVersion = response.settings.version
                defaults.set(appliedVersion, forKey: Key.appliedVersion)
                await postStatus(model: model, force: true)
                await postApps(model: model)
                registerForPushIfPossible()
                await postPushIfNeeded()
                return true
            }
        } catch let error as FamilyAPIError where error.status == 401 || error.status == 404 {
            lastError = "The link is no longer valid. Tap Link to a Parent to try again."
            cancelPairing()
            return true
        } catch {
            // Network trouble while waiting: keep polling until the code expires.
            lastError = error.localizedDescription
        }
        return false
    }

    // MARK: - Push

    private var pushRequested = false

    /// Asks iOS for the APNs token. Safe to call more than once: the request
    /// to iOS only happens once per launch.
    func registerForPushIfPossible() {
        guard !pushRequested else { return }
        pushRequested = true
        Notifier.requestAuthorization()
        UIApplication.shared.registerForRemoteNotifications()
    }

    /// Called by the app delegate with the APNs device token as hex. The token
    /// is sent to the Worker when this phone is linked, and again on the next
    /// link when it is not linked yet.
    func registerPushToken(_ hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty else { return }
        pushToken = cleaned
        defaults.set(cleaned, forKey: Key.pushToken)
        Task { [weak self] in
            await self?.postPushIfNeeded()
        }
    }

    private func postPushIfNeeded() async {
        guard linked, hasCredentials, let pushToken, !pushToken.isEmpty else { return }
        if defaults.string(forKey: Key.pushSent) == pushToken { return }
        let body: [String: Any] = ["platform": "ios", "token": pushToken]
        do {
            _ = try await send("POST", "/push", body: body)
            defaults.set(pushToken, forKey: Key.pushSent)
        } catch {
            // Best effort: the next sync tries again.
        }
    }

    /// Handles a push from the Worker. The payload only says something
    /// changed; the settings are still pulled from the server.
    func handlePush() {
        pushToken = defaults.string(forKey: Key.pushToken)
        guard linked, let model = attachedModel else { return }
        // The push banner already told the user. Do not raise a second local
        // notification for the same settings change.
        suppressLocalSyncNote = true
        Task { [weak self] in
            await self?.tick(model: model, force: true)
        }
    }

    /// Saves the name the parent phone shows for this phone. An empty name
    /// clears it, so the model name is used. The parent sees the new name on
    /// the next status sync.
    func savePhoneName(_ raw: String, model: ProtectionModel) async {
        let value = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        if value.isEmpty {
            defaults.removeObject(forKey: Key.phoneName)
        } else {
            defaults.set(value, forKey: Key.phoneName)
        }
        phoneName = value
        await tick(model: model, force: true)
    }

    // MARK: - Sync

    /// Pulls settings and pushes status. Called from the app refresh and the
    /// 20-second heartbeat. Throttled so it never hammers the server.
    func tick(model: ProtectionModel, force: Bool = false) async {
        guard isConfigured else { return }
        if !linked {
            if linkCode != nil, pollTask == nil {
                startPolling(model: model)
            }
            return
        }
        if !force, let lastTickAt, Date().timeIntervalSince(lastTickAt) < 120 {
            return
        }
        lastTickAt = .now
        isSyncing = true
        defer {
            isSyncing = false
            suppressLocalSyncNote = false
        }

        do {
            let data = try await send("GET", "/sync")
            let response = try JSONDecoder().decode(FamilySyncResponse.self, from: data)
            guard response.linked else {
                // The parent removed this phone from the family.
                clearCredentials()
                lastError = "A parent unlinked this phone."
                return
            }
            let previousStates = Dictionary(requests.map { ($0.id, $0.state) }, uniquingKeysWith: { first, _ in first })
            requests = response.requests ?? []
            // Tell the child when a parent answers one of their site requests,
            // even if the push was missed.
            for request in requests where previousStates[request.id] == "open" && !request.isOpen {
                lastSyncMessage = request.state == "allowed"
                    ? "Your parent accepted \(request.domain)."
                    : "Your parent declined \(request.domain)."
            }
            parentName = response.parentName
            defaults.set(parentName, forKey: Key.parentName)
            lastSyncAt = .now
            lastError = nil
            // Apply when the parent changed something, and also when a change
            // could not be applied earlier (for example the adult filter while
            // Screen Time access was off).
            let settings = response.settings
            let parentChanged = settings.version != appliedVersion
            let summary = changeSummary(settings, model: model)
            let needsApply = parentChanged
                || (settings.adultFilter != model.adultFilterOn && model.isAuthorized)
                || settings.gamblingFilter != model.gamblingFilterOn
                || settings.filterVpn != model.filterVpnOn
                || settings.keywords != model.userKeywords
                || settings.appLimits != model.parentAppLimits
                || settings.scheduleOn != model.limitScheduleOn
                || settings.scheduleStart != model.limitScheduleStart
                || settings.scheduleEnd != model.limitScheduleEnd
                || settings.scheduleApps != model.parentScheduleApps
                || settings.extraSchedules != model.extraSchedules
                || (Set(settings.blockedApps) != Set(model.parentBlockedApps)
                    && Set(settings.blockedApps) != Set(model.dismissedParentBlockedApps))
                || settings.skinMask != model.skinFilterOn
                || settings.quietOn != model.bedtimeOn
                || settings.quietStart != model.bedtimeStart
                || settings.quietEnd != model.bedtimeEnd
                || settings.paused != model.restrictionsPaused
                || settings.dailyLimit != model.dailyLimitMinutes
                || settings.keepEssentials != model.keepEssentialsOn
                || settings.allowOtherVPN != model.allowOtherVPN
                || settings.denyRemoval != model.appRemovalBlocked
                || settings.denyInstalls != model.appInstallsBlocked
                || settings.parentOnly != model.parentOnlySettings
                || settings.allow != model.allowedSites
            if needsApply {
                await apply(settings, to: model)
                appliedVersion = settings.version
                defaults.set(appliedVersion, forKey: Key.appliedVersion)
                if parentChanged {
                    let body = summary.isEmpty
                        ? "The settings from \(parentName ?? "your parent") are now on this phone."
                        : "\(summary) from \(parentName ?? "your parent")."
                    lastSyncMessage = "Synced with parent"
                    if !suppressLocalSyncNote {
                        Notifier.post(title: "Synced with parent", body: body)
                    }
                }
            }
            // A parent set a new PIN for this phone. Apply it, then tell the
            // server to drop the pending PIN so it is not kept there.
            if let pin = response.pendingPin, pin.count == 6, pin.allSatisfy(\.isNumber),
               PINStore.shared.save(pin) {
                _ = try? await send("POST", "/pin/ack", body: [:])
                lastSyncMessage = "PIN changed by a parent."
                if !suppressLocalSyncNote {
                    Notifier.post(
                        title: "PIN changed",
                        body: "Your parent changed the PIN on this phone."
                    )
                }
            }
            registerForPushIfPossible()
            await postStatus(model: model, force: force)
            await postApps(model: model)
            await postPushIfNeeded()
        } catch let error as FamilyAPIError where error.status == 401 || error.status == 404 {
            clearCredentials()
            lastError = "A parent unlinked this phone."
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Site requests

    /// Asks a parent to allow one site. Returns true when the request reached
    /// the server. The request is read back on the next sync too.
    @discardableResult
    func requestSite(domain raw: String, note: String) async -> Bool {
        guard linked, hasCredentials else {
            lastError = "Link this phone to a parent first."
            return false
        }
        guard let domain = Self.normaliseDomain(raw) else {
            lastError = "Enter a site name like example.com."
            return false
        }
        guard !isRequesting else { return false }
        isRequesting = true
        defer { isRequesting = false }
        var body: [String: Any] = ["domain": domain]
        let cleanedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanedNote.isEmpty { body["note"] = String(cleanedNote.prefix(140)) }
        do {
            let data = try await send("POST", "/request", body: body)
            let response = try JSONDecoder().decode(FamilyRequestResponse.self, from: data)
            requests.removeAll { $0.id == response.request.id }
            requests.insert(response.request, at: 0)
            if requests.count > 20 { requests = Array(requests.prefix(20)) }
            lastError = nil
            lastSyncMessage = "Request sent to your parent"
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// Asks a parent for extra screen time today. This is a normal change
    /// request, so the parent can accept or decline it in Alerts.
    @discardableResult
    func requestMoreTime(model: ProtectionModel, minutes: Int = 15) async -> Bool {
        guard linked, hasCredentials else {
            lastError = "Link this phone to a parent first."
            return false
        }
        guard model.dailyLimitMinutes > 0 else {
            lastError = "Your parent has not set a daily limit."
            return false
        }
        guard !isAskingMoreTime else { return false }
        isAskingMoreTime = true
        defer { isAskingMoreTime = false }
        let next = min(12 * 60, model.dailyLimitMinutes + minutes)
        let body: [String: Any] = [
            "kind": "request",
            "detail": "Asked for \(minutes) more minutes today.",
            "change": ["key": "dailyLimit", "value": next],
        ]
        do {
            _ = try await send("POST", "/event", body: body)
            lastError = nil
            lastSyncMessage = "Asked for \(minutes) more minutes"
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// The name of this phone, for the parent app. A name saved in the app
    /// comes first. Since iOS 16 `UIDevice.name` returns the generic word
    /// "iPhone" unless the app holds a special entitlement, so fall back to
    /// the marketing model name.
    static var deviceName: String {
        let custom = (UserDefaults.standard.string(forKey: Key.phoneName) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        let name = UIDevice.current.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, !["iPhone", "iPad", "iPod touch"].contains(name) {
            return name
        }
        return marketingName
    }

    /// The short model name the parent sees, like "15 Pro" instead of the
    /// hardware id "iPhone16,1".
    static var deviceModel: String {
        let full = marketingName
        return full.hasPrefix("iPhone ") ? String(full.dropFirst("iPhone ".count)) : full
    }

    /// The full marketing name, like "iPhone 15 Pro", from the hardware
    /// identifier in `uname`. An unknown identifier is shown as it is.
    private static var marketingName: String {
        var info = utsname()
        uname(&info)
        let machine = withUnsafePointer(to: &info.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        if machine.isEmpty { return UIDevice.current.model }
        return modelNames[machine] ?? machine
    }

    /// Hardware identifiers of every iPhone model, from the original iPhone
    /// to the iPhone 17 line. The parent app shows the short form ("15 Pro").
    private static let modelNames: [String: String] = [
        // Original, 3G, 3GS
        "iPhone1,1": "iPhone",
        "iPhone1,2": "iPhone 3G",
        "iPhone2,1": "iPhone 3GS",
        // iPhone 4 and 4S
        "iPhone3,1": "iPhone 4",
        "iPhone3,2": "iPhone 4",
        "iPhone3,3": "iPhone 4",
        "iPhone4,1": "iPhone 4S",
        // iPhone 5 line
        "iPhone5,1": "iPhone 5",
        "iPhone5,2": "iPhone 5",
        "iPhone5,3": "iPhone 5c",
        "iPhone5,4": "iPhone 5c",
        "iPhone6,1": "iPhone 5s",
        "iPhone6,2": "iPhone 5s",
        // iPhone 6 line
        "iPhone7,1": "iPhone 6 Plus",
        "iPhone7,2": "iPhone 6",
        "iPhone8,1": "iPhone 6s",
        "iPhone8,2": "iPhone 6s Plus",
        "iPhone8,4": "iPhone SE (1st generation)",
        // iPhone 7 and 8 lines
        "iPhone9,1": "iPhone 7",
        "iPhone9,2": "iPhone 7 Plus",
        "iPhone9,3": "iPhone 7",
        "iPhone9,4": "iPhone 7 Plus",
        "iPhone10,1": "iPhone 8",
        "iPhone10,2": "iPhone 8 Plus",
        "iPhone10,3": "iPhone X",
        "iPhone10,4": "iPhone 8",
        "iPhone10,5": "iPhone 8 Plus",
        "iPhone10,6": "iPhone X",
        // iPhone XS and XR
        "iPhone11,2": "iPhone XS",
        "iPhone11,4": "iPhone XS Max",
        "iPhone11,6": "iPhone XS Max",
        "iPhone11,8": "iPhone XR",
        // iPhone 11 and SE (2nd generation)
        "iPhone12,1": "iPhone 11",
        "iPhone12,3": "iPhone 11 Pro",
        "iPhone12,5": "iPhone 11 Pro Max",
        "iPhone12,8": "iPhone SE (2nd generation)",
        // iPhone 12
        "iPhone13,1": "iPhone 12 mini",
        "iPhone13,2": "iPhone 12",
        "iPhone13,3": "iPhone 12 Pro",
        "iPhone13,4": "iPhone 12 Pro Max",
        // iPhone 13
        "iPhone14,2": "iPhone 13 Pro",
        "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,4": "iPhone 13 mini",
        "iPhone14,5": "iPhone 13",
        // iPhone SE (3rd generation) and iPhone 14
        "iPhone14,6": "iPhone SE (3rd generation)",
        "iPhone14,7": "iPhone 14",
        "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro",
        "iPhone15,3": "iPhone 14 Pro Max",
        // iPhone 15
        "iPhone15,4": "iPhone 15",
        "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro",
        "iPhone16,2": "iPhone 15 Pro Max",
        // iPhone 16
        "iPhone17,1": "iPhone 16 Pro",
        "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,3": "iPhone 16",
        "iPhone17,4": "iPhone 16 Plus",
        "iPhone17,5": "iPhone 16e",
        // iPhone 17 and iPhone Air
        "iPhone18,1": "iPhone 17 Pro",
        "iPhone18,2": "iPhone 17 Pro Max",
        "iPhone18,3": "iPhone 17",
        "iPhone18,4": "iPhone Air",
    ]

    private static func normaliseDomain(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://"] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
        }
        if let slash = name.firstIndex(of: "/") { name = String(name[..<slash]) }
        if name.hasSuffix(".") { name.removeLast() }
        guard name.contains("."), !name.contains(" "), name.count <= 253 else { return nil }
        guard name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }),
              !name.contains("..")
        else { return nil }
        return name
    }

    private func apply(_ settings: FamilySettings, to model: ProtectionModel) async {
        await model.applyFamilySettings(settings)
    }

    /// A short list of what the parent changed, for the sync notification.
    private func changeSummary(_ settings: FamilySettings, model: ProtectionModel) -> String {
        var parts: [String] = []
        if settings.adultFilter != model.adultFilterOn {
            parts.append(settings.adultFilter ? "Adult filter on" : "Adult filter off")
        }
        if settings.gamblingFilter != model.gamblingFilterOn {
            parts.append(settings.gamblingFilter ? "Gambling filter on" : "Gambling filter off")
        }
        if settings.skinMask != model.skinFilterOn {
            parts.append(settings.skinMask ? "Skin filter on" : "Skin filter off")
        }
        if settings.filterVpn != model.filterVpnOn {
            parts.append(settings.filterVpn ? "Filter VPN on" : "Filter VPN off")
        }
        if settings.keywords != model.userKeywords {
            parts.append("Blocked keywords changed")
        }
        if settings.appLimits != model.parentAppLimits {
            parts.append("App limits changed")
        }
        if settings.extraSchedules != model.extraSchedules {
            parts.append("Extra schedule changed")
        }
        if settings.scheduleOn != model.limitScheduleOn
            || settings.scheduleStart != model.limitScheduleStart
            || settings.scheduleEnd != model.limitScheduleEnd
            || settings.scheduleApps != model.parentScheduleApps {
            parts.append(settings.scheduleOn ? "App schedule set" : "App schedule off")
        }
        if Self.normaliseSites(settings.sites) != model.blockedDomains {
            parts.append("Blocked sites changed")
        }
        if settings.allow != model.allowedSites {
            parts.append("Allowed sites changed")
        }
        if Set(settings.blockedApps) != Set(model.parentBlockedApps),
           Set(settings.blockedApps) != Set(model.dismissedParentBlockedApps) {
            parts.append("Blocked apps changed")
        }
        if settings.quietOn != model.bedtimeOn
            || settings.quietStart != model.bedtimeStart
            || settings.quietEnd != model.bedtimeEnd {
            parts.append(settings.quietOn ? "Quiet hours set" : "Quiet hours off")
        }
        if settings.paused != model.restrictionsPaused {
            parts.append(settings.paused ? "Restrictions paused" : "Restrictions resumed")
        }
        if settings.dailyLimit != model.dailyLimitMinutes {
            parts.append(settings.dailyLimit > 0 ? "Daily limit changed" : "Daily limit off")
        }
        if settings.keepEssentials != model.keepEssentialsOn {
            parts.append(settings.keepEssentials ? "Phone and Messages kept on" : "Phone and Messages restricted")
        }
        if settings.allowOtherVPN != model.allowOtherVPN {
            parts.append(settings.allowOtherVPN ? "Other VPNs allowed" : "Other VPNs blocked")
        }
        if settings.denyRemoval != model.appRemovalBlocked {
            parts.append(settings.denyRemoval ? "Netlock deletion blocked" : "Netlock deletion allowed")
        }
        if settings.denyInstalls != model.appInstallsBlocked {
            parts.append(settings.denyInstalls ? "New installs blocked" : "New installs allowed")
        }
        if settings.parentOnly != model.parentOnlySettings {
            parts.append(settings.parentOnly ? "Child settings locked" : "Child settings unlocked")
        }
        return parts.prefix(2).joined(separator: ", ")
    }

    private static func normaliseSites(_ raw: [String]) -> [String] {
        var out: [String] = []
        for item in raw {
            let name = item.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !name.isEmpty, !out.contains(name) else { continue }
            out.append(name)
            if out.count >= 50 { break }
        }
        return out
    }

    // MARK: - Events for the parent

    /// Tells the parent phone that something changed on this phone, or that
    /// someone tried to change protection. Best effort: a failed report never
    /// disturbs the filter. The Worker drops repeats within one minute.
    func report(kind: String, detail: String, change: [String: Any]? = nil) {
        guard linked, hasCredentials else { return }
        Task { [weak self] in
            guard let self else { return }
            var body: [String: Any] = ["kind": kind, "detail": detail]
            if let change { body["change"] = change }
            _ = try? await self.send("POST", "/event", body: body)
        }
    }

    /// Turns the text of a PIN-gated request into the exact setting change the
    /// child wants, so the parent app does not have to guess from the text.
    static func changeRequest(for title: String) -> [String: Any]? {
        let text = title.lowercased()
        func change(_ key: String, _ value: Any) -> [String: Any] { ["key": key, "value": value] }
        if text.contains("turn off adult content") { return change("adultFilter", false) }
        if text.contains("turn off gambling") { return change("gamblingFilter", false) }
        if text.contains("turn on gambling") { return change("gamblingFilter", true) }
        if text.contains("turn off the skin filter") { return change("skinMask", false) }
        if text.contains("turn off the filter vpn") { return change("filterVpn", false) }
        if text.contains("pause restrictions") { return change("paused", true) }
        if text.contains("turn off the schedule") { return change("scheduleOn", false) }
        if text.contains("turn off the daily limit") { return change("dailyLimit", 0) }
        if text.contains("turn off quiet hours") || text.contains("turn off bedtime") {
            return change("quietOn", false)
        }
        if text.contains("allow new app installs") { return change("denyInstalls", false) }
        if text.contains("allow netlock to be deleted") { return change("denyRemoval", false) }
        return nil
    }

    /// Called when a push says the parent accepted or declined a request. The
    /// banner already told the user; this adds an in-app line and refreshes.
    func handleRequestAnswer(title: String, body: String) {
        let accepted = title.localizedCaseInsensitiveContains("accepted")
        let message = accepted ? "Your parent accepted your request." : "Your parent declined your request."
        lastSyncMessage = message
        attachedModel?.message = message
        handlePush()
    }

    /// Sends the list of apps on this phone so the parent can pick which ones
    /// to block. Only sent again when the list changes.
    private func postApps(model: ProtectionModel) async {
        guard linked, hasCredentials else { return }
        let apps = await AppDetector.installedForParent()
        guard !apps.isEmpty else { return }
        let encoded = (try? JSONEncoder().encode(apps)) ?? Data()
        if defaults.data(forKey: Key.sentApps) == encoded { return }
        let body: [String: Any] = [
            "apps": apps.map { ["id": $0.id, "name": $0.name] as [String: Any] }
        ]
        do {
            _ = try await send("POST", "/apps", body: body)
            defaults.set(encoded, forKey: Key.sentApps)
        } catch {
            // Best effort: the next sync tries again.
        }
    }

    private func postStatus(model: ProtectionModel, force: Bool = false) async {
        guard hasCredentials else { return }
        if !force, let lastStatusAt, Date().timeIntervalSince(lastStatusAt) < 30 {
            return
        }
        lastStatusAt = .now
        let canary: String
        switch model.canaryResult {
        case .filtered: canary = "filtered"
        case .leaking: canary = "leaking"
        default: canary = "unknown"
        }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let payload = FamilyStatusPayload(
            running: model.dnsEnabled,
            paused: model.filterPaused || model.restrictionsPaused,
            revoked: model.isScreenTimeRevoked || !model.isAuthorized,
            pinSet: model.pinSet,
            queries: model.weekly.last?.queries ?? 0,
            blocked: NetlockShared.blockedToday,
            // iOS does not give this app a reliable whole-device screen time
            // total, so send 0 instead of an invented number.
            screenMinutes: 0,
            canary: canary,
            appVersion: version,
            deviceName: Self.deviceName,
            deviceModel: Self.deviceModel
        )
        do {
            let body = try JSONEncoder().encode(payload)
            _ = try await send("POST", "/status", rawBody: body)
        } catch {
            // A failed status report must never disturb the filter.
        }
    }

    // MARK: - Unlink

    /// Asks the parent to end the link. The link stays active until a parent
    /// confirms it on the parent phone, so a child phone cannot silently drop
    /// off the family. The filter keeps working either way.
    func unlink() async {
        guard isConfigured else {
            clearCredentials()
            lastError = nil
            return
        }
        do {
            _ = try await send("POST", "/unlink")
            lastError = nil
            lastSyncMessage = "Unlink request sent to your parent"
        } catch let error as FamilyAPIError where error.status == 401 || error.status == 404 {
            clearCredentials()
            lastError = "A parent unlinked this phone."
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Forgets the child link on this phone only. It does not contact the
    /// server, so a local factory reset leaves the family and children alone.
    func forgetLocalLink() {
        clearCredentials()
    }

    private func clearCredentials() {
        pollTask?.cancel()
        pollTask = nil
        attachedModel?.releaseParentOnlyLock()
        childId = nil
        secret = nil
        linked = false
        parentName = nil
        linkCode = nil
        codeExpiresAt = nil
        appliedVersion = 0
        lastSyncAt = nil
        lastSyncMessage = nil
        lastStatusAt = nil
        lastTickAt = nil
        requests = []
        defaults.removeObject(forKey: Key.childId)
        defaults.removeObject(forKey: Key.secret)
        defaults.removeObject(forKey: Key.linked)
        defaults.removeObject(forKey: Key.parentName)
        defaults.removeObject(forKey: Key.appliedVersion)
        defaults.removeObject(forKey: Key.code)
        defaults.removeObject(forKey: Key.codeExpiresAt)
        defaults.removeObject(forKey: Key.sentApps)
        defaults.removeObject(forKey: Key.pushSent)
        FamilyKeychain.deleteAll()
    }

    private func persistCredentials() {
        if let childId { FamilyKeychain.writeChildId(childId) }
        if let secret { FamilyKeychain.writeSecret(secret) }
        defaults.set(linked, forKey: Key.linked)
        defaults.set(appliedVersion, forKey: Key.appliedVersion)
    }

    // MARK: - Networking

    /// Child requests carry the secret in the Authorization header and the
    /// child id in X-Child-Id. The secret never goes in a URL.
    private var authHeaders: [String: String] {
        guard let childId, let secret else { return [:] }
        return [
            "Authorization": "Bearer \(secret)",
            "X-Child-Id": childId,
        ]
    }

    private func send(
        _ method: String,
        _ path: String,
        body: [String: Any]? = nil,
        rawBody: Data? = nil
    ) async throws -> Data {
        guard let base = URL(string: workerURL), var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw FamilyAPIError(status: 0, message: "The server URL is not valid.")
        }
        components.path = (components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path) + path
        guard let url = components.url else {
            throw FamilyAPIError(status: 0, message: "The server URL is not valid.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (name, value) in authHeaders {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if let rawBody {
            request.httpBody = rawBody
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw FamilyAPIError(status: 0, message: "Could not reach the server. Check the connection.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let message = (try? JSONDecoder().decode(FamilyErrorBody.self, from: data))?.error
                ?? "The server answered with an error (\(status))."
            throw FamilyAPIError(status: status, message: message)
        }
        return data
    }
}
