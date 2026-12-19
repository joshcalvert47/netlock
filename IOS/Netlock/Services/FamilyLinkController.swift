import Foundation
import Observation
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

/// The settings a parent phone can change. The same shape as the Worker's
/// `child:{id}:settings` record.
struct FamilySettings: Codable, Equatable {
    var adultFilter: Bool
    var skinMask: Bool
    var sites: [String]
    var allow: [AllowedSite]
    var blockedApps: [String]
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
        skinMask: Bool,
        sites: [String],
        allow: [AllowedSite],
        blockedApps: [String],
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
        self.skinMask = skinMask
        self.sites = sites
        self.allow = allow
        self.blockedApps = blockedApps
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
        skinMask = try c.decodeIfPresent(Bool.self, forKey: .skinMask) ?? true
        sites = try c.decodeIfPresent([String].self, forKey: .sites) ?? []
        allow = try c.decodeIfPresent([AllowedSite].self, forKey: .allow) ?? []
        blockedApps = try c.decodeIfPresent([String].self, forKey: .blockedApps) ?? []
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
    let serverTime: Double?
}

private struct FamilyStatusPayload: Codable {
    let running: Bool
    let paused: Bool
    let revoked: Bool
    let pinSet: Bool
    let queries: Int
    let blocked: Int
    let canary: String
    let appVersion: String
}

private struct FamilyErrorBody: Codable {
    let error: String?
}

struct FamilyAPIError: LocalizedError {
    let status: Int
    let message: String
    var errorDescription: String? { message }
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

    /// The public family server. It is the same for every family.
    static let serverURL = "https://netlock.jcalv.workers.dev"

    private enum Key {
        static let childId = "familyChildId"
        static let secret = "familySecret"
        static let linked = "familyLinked"
        static let parentName = "familyParentName"
        static let appliedVersion = "familyAppliedVersion"
        static let code = "familyLinkCode"
        static let codeExpiresAt = "familyLinkCodeExpiresAt"
        static let sentApps = "familySentInstalledApps"
    }

    private let defaults = UserDefaults.standard

    /// The fixed public family server address.
    var workerURL: String { Self.serverURL }
    private(set) var childId: String?
    private(set) var secret: String?
    private(set) var linked = false
    private(set) var parentName: String?
    /// The 8-character code while waiting for a parent to claim this phone.
    private(set) var linkCode: String?
    private(set) var codeExpiresAt: Date?
    private(set) var lastSyncAt: Date?
    /// Short line shown in the family link sheet after a parent change lands.
    private(set) var lastSyncMessage: String?
    private(set) var lastError: String?
    private(set) var isSyncing = false
    private(set) var isPairing = false

    private var appliedVersion = 0
    private var lastTickAt: Date?
    private var lastStatusAt: Date?
    private var pollTask: Task<Void, Never>?

    private init() {
        childId = defaults.string(forKey: Key.childId)
        secret = defaults.string(forKey: Key.secret)
        linked = defaults.bool(forKey: Key.linked)
        parentName = defaults.string(forKey: Key.parentName)
        appliedVersion = defaults.integer(forKey: Key.appliedVersion)
        linkCode = defaults.string(forKey: Key.code)
        if let stamp = defaults.object(forKey: Key.codeExpiresAt) as? Date {
            codeExpiresAt = stamp
        }
        if let expiry = codeExpiresAt, expiry <= .now, !linked {
            clearCredentials()
        }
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
            lastError = "The family server address is not valid."
            return
        }
        guard !isPairing else { return }
        isPairing = true
        lastError = nil
        defer { isPairing = false }

        let deviceName = UIDevice.current.name
        // Send the settings this phone has now, so the parent sees the real
        // state on the first link instead of blank defaults.
        let current = FamilySettings(
            adultFilter: model.adultFilterOn,
            skinMask: model.skinFilterOn,
            sites: model.blockedDomains,
            allow: model.allowedSites,
            blockedApps: model.parentBlockedApps,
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
            "platform": "ios",
            "model": UIDevice.current.model,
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
            linkCode = start.code
            codeExpiresAt = Date().addingTimeInterval(TimeInterval(start.expiresIn))
            persistCredentials()
            defaults.set(start.code, forKey: Key.code)
            defaults.set(codeExpiresAt, forKey: Key.codeExpiresAt)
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
            let data = try await send("GET", "/sync", query: childQuery)
            let response = try JSONDecoder().decode(FamilySyncResponse.self, from: data)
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
                await postApps()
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
        if !force, let lastTickAt, Date().timeIntervalSince(lastTickAt) < 10 {
            return
        }
        lastTickAt = .now
        isSyncing = true
        defer { isSyncing = false }

        do {
            let data = try await send("GET", "/sync", query: childQuery)
            let response = try JSONDecoder().decode(FamilySyncResponse.self, from: data)
            guard response.linked else {
                // The parent removed this phone from the family.
                clearCredentials()
                lastError = "A parent unlinked this phone."
                return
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
            if needsApply {
                await apply(settings, to: model)
                appliedVersion = settings.version
                defaults.set(appliedVersion, forKey: Key.appliedVersion)
                if parentChanged {
                    let body = summary.isEmpty
                        ? "The settings from \(parentName ?? "your parent") are now on this phone."
                        : "\(summary) from \(parentName ?? "your parent")."
                    lastSyncMessage = "Synced with parent"
                    Notifier.post(title: "Synced with parent", body: body)
                }
            }
            await postStatus(model: model, force: force)
            await postApps()
        } catch let error as FamilyAPIError where error.status == 401 || error.status == 404 {
            clearCredentials()
            lastError = "A parent unlinked this phone."
        } catch {
            lastError = error.localizedDescription
        }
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
        if settings.skinMask != model.skinFilterOn {
            parts.append(settings.skinMask ? "Skin filter on" : "Skin filter off")
        }
        if Self.normaliseSites(settings.sites) != model.blockedDomains {
            parts.append("Blocked sites changed")
        }
        if settings.allow.count != model.allowedSites.count {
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
    func report(kind: String, detail: String) {
        guard linked, hasCredentials else { return }
        Task { [weak self] in
            guard let self else { return }
            let body: [String: Any] = ["kind": kind, "detail": detail]
            _ = try? await self.send("POST", "/event", query: self.childQuery, body: body)
        }
    }

    /// Sends the list of apps on this phone so the parent can pick which ones
    /// to block. Only sent again when the list changes.
    private func postApps() async {
        guard linked, hasCredentials else { return }
        let apps = await AppDetector.installedForParent()
        guard !apps.isEmpty else { return }
        let encoded = (try? JSONEncoder().encode(apps)) ?? Data()
        if defaults.data(forKey: Key.sentApps) == encoded { return }
        let body: [String: Any] = [
            "apps": apps.map { ["id": $0.id, "name": $0.name] as [String: Any] }
        ]
        do {
            _ = try await send("POST", "/apps", query: childQuery, body: body)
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
            canary: canary,
            appVersion: version
        )
        do {
            let body = try JSONEncoder().encode(payload)
            _ = try await send("POST", "/status", query: childQuery, rawBody: body)
        } catch {
            // A failed status report must never disturb the filter.
        }
    }

    // MARK: - Unlink

    /// Ends the link from this phone. The filter keeps working with the
    /// settings already applied.
    func unlink() async {
        if isConfigured {
            _ = try? await send("POST", "/unlink", query: childQuery)
        }
        clearCredentials()
        lastError = nil
    }

    private func clearCredentials() {
        pollTask?.cancel()
        pollTask = nil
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
        defaults.removeObject(forKey: Key.childId)
        defaults.removeObject(forKey: Key.secret)
        defaults.removeObject(forKey: Key.linked)
        defaults.removeObject(forKey: Key.parentName)
        defaults.removeObject(forKey: Key.appliedVersion)
        defaults.removeObject(forKey: Key.code)
        defaults.removeObject(forKey: Key.codeExpiresAt)
        defaults.removeObject(forKey: Key.sentApps)
    }

    private func persistCredentials() {
        defaults.set(childId, forKey: Key.childId)
        defaults.set(secret, forKey: Key.secret)
        defaults.set(linked, forKey: Key.linked)
        defaults.set(appliedVersion, forKey: Key.appliedVersion)
    }

    // MARK: - Networking

    private var childQuery: [URLQueryItem] {
        [
            URLQueryItem(name: "childId", value: childId ?? ""),
            URLQueryItem(name: "secret", value: secret ?? ""),
        ]
    }

    private func send(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: [String: Any]? = nil,
        rawBody: Data? = nil
    ) async throws -> Data {
        guard let base = URL(string: workerURL), var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw FamilyAPIError(status: 0, message: "The family server URL is not valid.")
        }
        components.path = (components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path) + path
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else {
            throw FamilyAPIError(status: 0, message: "The family server URL is not valid.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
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
            throw FamilyAPIError(status: 0, message: "Could not reach the family server. Check the connection.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let message = (try? JSONDecoder().decode(FamilyErrorBody.self, from: data))?.error
                ?? "The family server answered with an error (\(status))."
            throw FamilyAPIError(status: status, message: message)
        }
        return data
    }
}
