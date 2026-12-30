import Foundation

/// A site a parent allowed, with an optional end time in milliseconds since
/// 1970. `until` nil means always. Matches the Worker's JSON shape.
struct ParentAllowedSite: Codable, Equatable, Hashable, Identifiable {
    var domain: String
    var until: Double?

    var id: String { domain + "|" + String(until ?? 0) }

    var expiryText: String {
        guard let until else { return "Always" }
        let date = Date(timeIntervalSince1970: until / 1000)
        if date <= .now { return "Expired" }
        return "Until \(date.formatted(date: .abbreviated, time: .shortened))"
    }
}

/// One app with a daily time limit, chosen by the parent.
struct ParentAppLimit: Codable, Equatable, Hashable, Identifiable {
    let id: String
    var minutes: Int
}

/// Another time window that blocks the same apps as the first schedule.
struct ExtraSchedule: Codable, Equatable, Hashable, Identifiable {
    var id: String
    var label: String
    var on: Bool
    var start: Int
    var end: Int

    var timeText: String {
        String(format: "%02d:%02d–%02d:%02d", start / 60, start % 60, end / 60, end % 60)
    }
}

/// The settings a parent phone can change on one child phone.
struct ChildSettings: Codable, Equatable {
    var adultFilter: Bool
    var gamblingFilter: Bool
    var skinMask: Bool
    var filterVpn: Bool
    var safeSearch: Bool
    var sites: [String]
    var allow: [ParentAllowedSite]
    var keywords: [String]
    var blockedApps: [String]
    var appsLocked: Bool
    var appLimits: [ParentAppLimit]
    var scheduleOn: Bool
    var scheduleStart: Int
    var scheduleEnd: Int
    var scheduleApps: [String]
    var extraSchedules: [ExtraSchedule]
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

    static let defaults = ChildSettings(
        adultFilter: true,
        gamblingFilter: true,
        skinMask: true,
        filterVpn: true,
        safeSearch: true,
        sites: [],
        allow: [],
        keywords: [],
        blockedApps: [],
        appsLocked: false,
        appLimits: [],
        scheduleOn: false,
        scheduleStart: 21 * 60,
        scheduleEnd: 7 * 60,
        scheduleApps: [],
        extraSchedules: [],
        quietOn: false,
        quietStart: 21 * 60,
        quietEnd: 7 * 60,
        paused: false,
        dailyLimit: 0,
        keepEssentials: true,
        allowOtherVPN: false,
        denyRemoval: true,
        denyInstalls: true,
        parentOnly: false,
        version: 1,
        updatedAt: nil
    )

    init(
        adultFilter: Bool,
        gamblingFilter: Bool = true,
        skinMask: Bool,
        filterVpn: Bool,
        safeSearch: Bool,
        sites: [String],
        allow: [ParentAllowedSite],
        keywords: [String],
        blockedApps: [String],
        appsLocked: Bool,
        appLimits: [ParentAppLimit],
        scheduleOn: Bool,
        scheduleStart: Int,
        scheduleEnd: Int,
        scheduleApps: [String],
        extraSchedules: [ExtraSchedule],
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
        allow = try c.decodeIfPresent([ParentAllowedSite].self, forKey: .allow) ?? []
        keywords = try c.decodeIfPresent([String].self, forKey: .keywords) ?? []
        blockedApps = try c.decodeIfPresent([String].self, forKey: .blockedApps) ?? []
        appsLocked = try c.decodeIfPresent(Bool.self, forKey: .appsLocked) ?? false
        appLimits = try c.decodeIfPresent([ParentAppLimit].self, forKey: .appLimits) ?? []
        scheduleOn = try c.decodeIfPresent(Bool.self, forKey: .scheduleOn) ?? false
        scheduleStart = try c.decodeIfPresent(Int.self, forKey: .scheduleStart) ?? 21 * 60
        scheduleEnd = try c.decodeIfPresent(Int.self, forKey: .scheduleEnd) ?? 7 * 60
        scheduleApps = try c.decodeIfPresent([String].self, forKey: .scheduleApps) ?? []
        extraSchedules = try c.decodeIfPresent([ExtraSchedule].self, forKey: .extraSchedules) ?? []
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

/// One app installed on the child phone, as reported by the child phone.
struct InstalledApp: Codable, Equatable, Hashable, Identifiable {
    let id: String
    let name: String
}

/// A JSON value of any simple type, for setting change requests.
enum JSONValue: Codable, Equatable {
    case bool(Bool)
    case number(Double)
    case string(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON value"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        }
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    var numberValue: Double? {
        if case .number(let value) = self { return value }
        return nil
    }

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var displayText: String {
        switch self {
        case .bool(let value): return value ? "On" : "Off"
        case .number(let value):
            if value == value.rounded() { return String(format: "%.0f", value) }
            return String(format: "%.1f", value)
        case .string(let value): return value
        }
    }
}

/// A setting change the child phone asked its parent to make.
struct ChildChange: Codable, Equatable {
    let key: String
    var value: JSONValue
}

/// One thing the child phone reported to the parent: a change done on the child
/// phone, a wrong PIN, or protection trouble.
struct ChildEvent: Codable, Equatable, Identifiable {
    let id: String
    let kind: String
    let detail: String
    let at: Double
    var decision: String? = nil
    var decidedAt: Double? = nil
    var change: ChildChange? = nil

    var date: Date { Date(timeIntervalSince1970: at / 1000) }

    var title: String {
        switch kind {
        case "pin": return "Wrong PIN entered"
        case "setting": return "Setting changed on the child phone"
        case "tamper": return "Protection trouble"
        case "request": return "Site request"
        case "unlink": return "Child asks to unlink"
        case "parent": return "Settings changed by a parent"
        default: return "Child phone activity"
        }
    }

    var symbol: String {
        switch kind {
        case "pin": return "key.slash"
        case "setting": return "slider.horizontal.3"
        case "tamper": return "exclamationmark.triangle.fill"
        case "request": return "questionmark.bubble.fill"
        case "unlink": return "link.badge.plus"
        case "parent": return "slider.horizontal.3"
        default: return "bell.fill"
        }
    }

    var timeText: String {
        let seconds = Date().timeIntervalSince(date)
        if seconds < 60 { return "Just now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) h ago" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

/// A blocked site the child phone asked its parent to allow.
struct ChildRequest: Codable, Equatable, Identifiable {
    let id: String
    var domain: String
    var note: String?
    var state: String
    var at: Double
    var decidedAt: Double?
    var until: Double?

    var isOpen: Bool { state == "open" }

    var stateText: String {
        switch state {
        case "allowed":
            guard let until else { return "Allowed always" }
            let date = Date(timeIntervalSince1970: until / 1000)
            if date <= .now { return "Allowed, expired" }
            return "Allowed until \(date.formatted(date: .abbreviated, time: .shortened))"
        case "denied": return "Denied"
        case "expired": return "Expired"
        default: return "Waiting for an answer"
        }
    }

    var timeText: String {
        let seconds = Date().timeIntervalSince(Date(timeIntervalSince1970: at / 1000))
        if seconds < 60 { return "Just now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) h ago" }
        return Date(timeIntervalSince1970: at / 1000).formatted(date: .abbreviated, time: .shortened)
    }
}

/// What the child phone last reported about itself.
struct ChildStatus: Codable, Equatable {
    var running: Bool?
    var paused: Bool?
    var revoked: Bool?
    var pinSet: Bool?
    var queries: Int?
    var blocked: Int?
    var canary: String?
    var appVersion: String?
    var lastSeen: Double?

    var stateText: String {
        if revoked == true { return "Screen Time access off" }
        if paused == true { return "Paused" }
        if running == true { return "Filter on" }
        return "Filter off"
    }

    var isHealthy: Bool {
        revoked != true && paused != true && running == true
    }

    var canaryText: String {
        switch canary {
        case "filtered": "Confirmed"
        case "leaking": "Bypassed"
        default: "Not tested"
        }
    }

    var lastSeenText: String {
        guard let lastSeen else { return "Never" }
        let date = Date(timeIntervalSince1970: lastSeen / 1000)
        let seconds = Date().timeIntervalSince(date)
        if seconds < 60 { return "Just now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) h ago" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

/// One day in the child phone's last-seven-days activity report.
struct ChildReportDay: Codable, Equatable, Identifiable {
    let date: String
    let queries: Int
    let blocked: Int
    let requests: Int
    let events: Int
    let screenMinutes: Int

    var id: String { date }

    var dateText: String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.dateFormat = "yyyy-MM-dd"
        guard let value = parser.date(from: date) else { return date }
        return value.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

/// A saved copy of one child's settings. Restoring applies it on next sync.
struct SettingsBackup: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let at: Double
    let settings: ChildSettings

    var dateText: String {
        Date(timeIntervalSince1970: at / 1000).formatted(date: .abbreviated, time: .shortened)
    }
}

struct ChildRecord: Codable, Identifiable, Equatable {
    var childId: String
    var name: String
    var deviceName: String?
    var platform: String?
    var model: String?
    var linkedAt: Double?
    var settings: ChildSettings
    var status: ChildStatus
    var events: [ChildEvent]?
    var requests: [ChildRequest]?
    var installedApps: [InstalledApp]?
    var report: [ChildReportDay]?
    var backups: [SettingsBackup]?

    var id: String { childId }

    var eventList: [ChildEvent] { events ?? [] }

    var requestList: [ChildRequest] { requests ?? [] }

    var openRequestList: [ChildRequest] { requestList.filter(\.isOpen) }

    var installedAppList: [InstalledApp] { installedApps ?? [] }

    var reportList: [ChildReportDay] { report ?? [] }

    var backupList: [SettingsBackup] { backups ?? [] }

    var reportedDeviceName: String {
        let value = (deviceName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? name : value
    }

    var deviceText: String {
        let device = reportedDeviceName
        // Skip the model when the name already holds it, e.g. "iPhone 15 Pro"
        // with the short model "15 Pro".
        if let model, !model.isEmpty,
           device.range(of: model, options: .caseInsensitive) == nil {
            return device.isEmpty ? model : "\(device) · \(model)"
        }
        if !device.isEmpty { return device }
        switch platform {
        case "ios": return "iPhone"
        case "android": return "Android"
        default: return "Phone"
        }
    }
}

struct ClaimResponse: Codable {
    let token: String
    let expiresAt: Double?
    let familyId: String?
    let childId: String
    let child: ChildRecord?
    let children: [ChildRecord]?
}

/// Alert types this parent phone wants to receive. Missing values mean on.
struct AlertFilters: Codable, Equatable {
    var request: Bool = true
    var setting: Bool = true
    var pin: Bool = true
    var tamper: Bool = true
    var unlink: Bool = true
    var parent: Bool = true

    static let defaults = AlertFilters()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        request = try c.decodeIfPresent(Bool.self, forKey: .request) ?? true
        setting = try c.decodeIfPresent(Bool.self, forKey: .setting) ?? true
        pin = try c.decodeIfPresent(Bool.self, forKey: .pin) ?? true
        tamper = try c.decodeIfPresent(Bool.self, forKey: .tamper) ?? true
        unlink = try c.decodeIfPresent(Bool.self, forKey: .unlink) ?? true
        parent = try c.decodeIfPresent(Bool.self, forKey: .parent) ?? true
    }

    func allows(_ kind: String) -> Bool {
        switch kind {
        case "request": return request
        case "setting": return setting
        case "pin": return pin
        case "tamper": return tamper
        case "unlink": return unlink
        case "parent": return parent
        default: return true
        }
    }

    mutating func set(_ kind: String, _ value: Bool) {
        switch kind {
        case "request": request = value
        case "setting": setting = value
        case "pin": pin = value
        case "tamper": tamper = value
        case "unlink": unlink = value
        case "parent": parent = value
        default: break
        }
    }

    var dictionary: [String: Bool] {
        ["request": request, "setting": setting, "pin": pin, "tamper": tamper, "unlink": unlink, "parent": parent]
    }
}

struct ChildrenResponse: Codable {
    let familyId: String?
    let expiresAt: Double?
    let renewSoon: Bool?
    let extraChildren: Int?
    let maxChildren: Int?
    let childCount: Int?
    let alertFilters: AlertFilters?
    let accountEmail: String?
    /// True when the signed-in account is the admin account. The parent token
    /// then works on the owner routes, so no separate owner login is needed.
    let isOwner: Bool?
    let children: [ChildRecord]
}

/// One pending invitation for another parent phone, sent by email.
struct ParentInviteRecord: Codable, Equatable, Identifiable {
    let id: String
    let email: String
    let createdAt: Double?
    let expiresAt: Double?
    let status: String?

    var expiresText: String {
        guard let expiresAt else { return "Expires soon" }
        let date = Date(timeIntervalSince1970: expiresAt / 1000)
        if date <= .now { return "Expired" }
        return "Expires \(date.formatted(date: .abbreviated, time: .shortened))"
    }
}

struct FamilyInviteResponse: Codable {
    let invite: ParentInviteRecord
}

struct FamilyInvitesResponse: Codable {
    let invites: [ParentInviteRecord]
}

struct RedeemCodeResponse: Codable {
    let extraChildren: Int
    let totalExtraChildren: Int
    let maxChildren: Int
    let childCount: Int
    let alreadyRedeemed: Bool?
}

struct OwnerLoginResponse: Codable {
    let token: String
    let expiresAt: Double
}

struct OwnerCodeRecord: Codable, Equatable, Identifiable {
    let id: String
    let extraChildren: Int
    let note: String
    let createdAt: Double
    let expiresAt: Double
    let revokedAt: Double?
    let redeemedAt: Double?
    let redeemedByFamilyId: String?
    let status: String

    var statusLabel: String {
        switch status {
        case "active": return "Active"
        case "used": return "Used"
        case "revoked": return "Revoked"
        case "expired": return "Expired"
        default: return status.capitalized
        }
    }

    var expiryText: String {
        "Expires \(Self.dateText(expiresAt))"
    }

    var detailText: String {
        switch status {
        case "used":
            let when = redeemedAt.map { Self.dateText($0) } ?? "earlier"
            if let family = redeemedByFamilyId, !family.isEmpty {
                return "Redeemed \(when) by family \(family)"
            }
            return "Redeemed \(when)"
        case "revoked":
            if let revokedAt {
                return "Revoked \(Self.dateText(revokedAt)) · \(expiryText)"
            }
            return expiryText
        case "expired":
            return expiryText
        default:
            return expiryText
        }
    }

    private static func dateText(_ milliseconds: Double) -> String {
        Date(timeIntervalSince1970: milliseconds / 1000)
            .formatted(date: .abbreviated, time: .shortened)
    }
}

struct OwnerCodeTotals: Codable, Equatable {
    let issued: Int
    let active: Int
    let used: Int
    let revoked: Int
    let expired: Int
    let extraChildrenIssued: Int
    let extraChildrenRedeemed: Int
}

struct OwnerCodesResponse: Codable {
    let codes: [OwnerCodeRecord]
    let totals: OwnerCodeTotals
}

struct OwnerCodeCreatedResponse: Codable {
    let code: String
    let record: OwnerCodeRecord
}

struct OwnerCodeRevokeResponse: Codable {
    let record: OwnerCodeRecord
}

struct ResetParentsResponse: Codable {
    let removed: Int
}

struct AlertFiltersResponse: Codable {
    let filters: AlertFilters
}

struct BackupResponse: Codable {
    let backup: SettingsBackup
    let backups: [SettingsBackup]
}

struct RestoreResponse: Codable {
    let settings: ChildSettings
    let backups: [SettingsBackup]
}

/// Answer to an email signup. The account exists now, but the email must be
/// verified with the 6-digit code before it can sign in.
struct SignupResponse: Codable {
    let ok: Bool?
    let email: String?
    let verifyRequired: Bool?
}

/// Answer to a successful email verify, sign-in or password reset: the parent
/// token for this phone and the family it belongs to.
struct AuthResponse: Codable {
    let token: String
    let expiresAt: Double?
    let familyId: String?
    let children: [ChildRecord]?
    let verifyRequired: Bool?
}

struct RefreshResponse: Codable {
    let token: String
    let expiresAt: Double?
    let familyId: String?
}

struct RequestAnswerResponse: Codable {
    let request: ChildRequest
    let settings: ChildSettings
}

struct EventAnswerResponse: Codable {
    let event: ChildEvent
}

struct ChildResponse: Codable {
    let child: ChildRecord
}

struct SettingsResponse: Codable {
    let settings: ChildSettings
}

struct NameResponse: Codable {
    let name: String
}

private struct ErrorBody: Codable {
    let error: String?
    let verifyRequired: Bool?
}

struct ParentAPIError: LocalizedError {
    let status: Int
    let message: String
    /// Raw answer body, so callers can read a 409 that carries fresh settings.
    let body: Data?
    /// True when a sign-in answer says the email still needs a code.
    let verifyRequired: Bool

    init(status: Int, message: String, body: Data? = nil, verifyRequired: Bool = false) {
        self.status = status
        self.message = message
        self.body = body
        self.verifyRequired = verifyRequired
    }

    var errorDescription: String? { message }
}

/// Talks to the family Worker. Every parent call carries the parent token in
/// the Authorization header; the Worker checks that the child belongs to the
/// token's family before it answers.
struct ParentAPI {
    let baseURL: URL

    init?(urlString: String) {
        var text = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              url.host != nil
        else { return nil }
        baseURL = url
    }

    /// Claims a code shown on a child phone. When `fromChildId` is a child in
    /// the same family, the server copies that child's settings, backups, week
    /// report and installed apps to the new phone and removes the old child.
    func claim(
        code: String,
        parentName: String,
        token: String?,
        fromChildId: String? = nil
    ) async throws -> ClaimResponse {
        var body: [String: Any] = [
            "code": code,
            "parentName": parentName,
        ]
        if let fromChildId, !fromChildId.isEmpty {
            body["fromChildId"] = fromChildId
        }
        let data = try await send("POST", "/pair/claim", token: token, body: body)
        return try JSONDecoder().decode(ClaimResponse.self, from: data)
    }

    func children(token: String) async throws -> ChildrenResponse {
        let data = try await send("GET", "/children", token: token)
        return try JSONDecoder().decode(ChildrenResponse.self, from: data)
    }

    func refreshToken(token: String) async throws -> RefreshResponse {
        let data = try await send("POST", "/parent/refresh", token: token)
        return try JSONDecoder().decode(RefreshResponse.self, from: data)
    }

    func revoke(token: String) async throws {
        _ = try await send("POST", "/parent/revoke", token: token)
    }

    func redeemCode(token: String, code: String) async throws -> RedeemCodeResponse {
        let data = try await send("POST", "/family/redeem", token: token, body: ["code": code])
        return try JSONDecoder().decode(RedeemCodeResponse.self, from: data)
    }

    /// Owner-only login. This token is separate from the parent token and
    /// never gives access to a family's children.
    func ownerLogin(password: String) async throws -> OwnerLoginResponse {
        let data = try await send("POST", "/owner/login", body: ["password": password])
        return try JSONDecoder().decode(OwnerLoginResponse.self, from: data)
    }

    func ownerLogout(token: String) async throws {
        _ = try await send("POST", "/owner/logout", token: token)
    }

    func ownerCodes(token: String) async throws -> OwnerCodesResponse {
        let data = try await send("GET", "/owner/codes", token: token)
        return try JSONDecoder().decode(OwnerCodesResponse.self, from: data)
    }

    func ownerCreateCode(token: String, extraChildren: Int, expiresInDays: Int, note: String) async throws -> OwnerCodeCreatedResponse {
        let body: [String: Any] = [
            "extraChildren": extraChildren,
            "expiresInDays": expiresInDays,
            "note": note,
        ]
        let data = try await send("POST", "/owner/codes", token: token, body: body)
        return try JSONDecoder().decode(OwnerCodeCreatedResponse.self, from: data)
    }

    func ownerRevokeCode(token: String, id: String) async throws -> OwnerCodeRecord {
        let data = try await send("POST", "/owner/codes/\(id)/revoke", token: token)
        return try JSONDecoder().decode(OwnerCodeRevokeResponse.self, from: data).record
    }

    func resetOtherParents(token: String) async throws -> Int {
        let data = try await send("POST", "/family/reset-parents", token: token)
        return try JSONDecoder().decode(ResetParentsResponse.self, from: data).removed
    }

    /// Invites another parent by email. They join this family by signing up
    /// with that email and typing the 6-digit code the server mails them.
    func inviteParent(token: String, email: String) async throws -> ParentInviteRecord {
        let data = try await send("POST", "/family/invite", token: token, body: ["email": email])
        return try JSONDecoder().decode(FamilyInviteResponse.self, from: data).invite
    }

    /// Pending invitations for other parents in this family.
    func familyInvites(token: String) async throws -> [ParentInviteRecord] {
        let data = try await send("GET", "/family/invites", token: token)
        return try JSONDecoder().decode(FamilyInvitesResponse.self, from: data).invites
    }

    func revokeInvite(token: String, id: String) async throws {
        _ = try await send("POST", "/family/invites/\(id)/revoke", token: token)
    }

    func saveAlertFilters(token: String, filters: AlertFilters) async throws -> AlertFilters {
        let data = try await send("POST", "/parent/alerts", token: token, body: ["filters": filters.dictionary])
        return try JSONDecoder().decode(AlertFiltersResponse.self, from: data).filters
    }

    func saveBackup(token: String, childId: String, name: String) async throws -> BackupResponse {
        let data = try await send("POST", "/child/\(childId)/backup", token: token, body: ["name": name])
        return try JSONDecoder().decode(BackupResponse.self, from: data)
    }

    func restoreBackup(token: String, childId: String, backupId: String) async throws -> RestoreResponse {
        let data = try await send("POST", "/child/\(childId)/restore", token: token, body: ["backupId": backupId])
        return try JSONDecoder().decode(RestoreResponse.self, from: data)
    }

    // MARK: - Email account

    /// Makes a new parent account. With a parent token, the account attaches
    /// to the family this phone is already linked to instead of a new one.
    func signup(email: String, password: String, name: String?, token: String?) async throws -> SignupResponse {
        var body: [String: Any] = ["email": email, "password": password]
        if let name, !name.isEmpty { body["name"] = name }
        let data = try await send("POST", "/auth/signup", token: token, body: body)
        return try JSONDecoder().decode(SignupResponse.self, from: data)
    }

    func verify(email: String, code: String) async throws -> AuthResponse {
        let data = try await send("POST", "/auth/verify", body: ["email": email, "code": code])
        return try JSONDecoder().decode(AuthResponse.self, from: data)
    }

    func resend(email: String) async throws {
        _ = try await send("POST", "/auth/resend", body: ["email": email])
    }

    /// Signs in to a parent account. A 403 with `verifyRequired` throws a
    /// ParentAPIError with `verifyRequired == true`; the server has already
    /// sent a fresh code to that email.
    func login(email: String, password: String) async throws -> AuthResponse {
        let data = try await send("POST", "/auth/login", body: ["email": email, "password": password])
        return try JSONDecoder().decode(AuthResponse.self, from: data)
    }

    func requestReset(email: String) async throws {
        _ = try await send("POST", "/auth/reset/request", body: ["email": email])
    }

    func confirmReset(email: String, code: String, newPassword: String) async throws -> AuthResponse {
        let data = try await send(
            "POST",
            "/auth/reset/confirm",
            body: ["email": email, "code": code, "newPassword": newPassword]
        )
        return try JSONDecoder().decode(AuthResponse.self, from: data)
    }

    func deleteFamily(token: String) async throws {
        _ = try await send("POST", "/family/delete", token: token)
    }

    func registerPush(token: String, deviceToken: String) async throws {
        _ = try await send("POST", "/parent/push", token: token, body: ["platform": "ios", "token": deviceToken])
    }

    func removePush(token: String) async throws {
        _ = try await send("DELETE", "/parent/push", token: token)
    }

    func answerEventRequest(
        token: String,
        childId: String,
        eventId: String,
        allow: Bool
    ) async throws -> ChildEvent {
        let data = try await send(
            "POST",
            "/child/\(childId)/event-request",
            token: token,
            body: ["eventId": eventId, "allow": allow]
        )
        return try JSONDecoder().decode(EventAnswerResponse.self, from: data).event
    }

    func answerRequest(
        token: String,
        childId: String,
        requestId: String,
        allow: Bool,
        minutes: Double?
    ) async throws -> RequestAnswerResponse {
        let body: [String: Any] = [
            "id": requestId,
            "allow": allow,
            "minutes": minutes.map { $0 as Any } ?? NSNull(),
        ]
        let data = try await send("POST", "/child/\(childId)/request", token: token, body: body)
        return try JSONDecoder().decode(RequestAnswerResponse.self, from: data)
    }

    func child(token: String, childId: String) async throws -> ChildRecord {
        let data = try await send("GET", "/child/\(childId)", token: token)
        return try JSONDecoder().decode(ChildResponse.self, from: data).child
    }

    func updateSettings(token: String, childId: String, settings: ChildSettings, quiet: Bool = false) async throws -> ChildSettings {
        var rawBody = try JSONEncoder().encode(settings)
        if quiet, var object = try JSONSerialization.jsonObject(with: rawBody) as? [String: Any] {
            object["quiet"] = true
            rawBody = try JSONSerialization.data(withJSONObject: object)
        }
        let data = try await send("POST", "/child/\(childId)/settings", token: token, rawBody: rawBody)
        return try JSONDecoder().decode(SettingsResponse.self, from: data).settings
    }

    func rename(token: String, childId: String, name: String) async throws -> String {
        let data = try await send("POST", "/child/\(childId)/name", token: token, body: ["name": name])
        return try JSONDecoder().decode(NameResponse.self, from: data).name
    }

    /// Sets a new parent PIN on the child phone. The child phone applies it on
    /// its next sync and then tells the server to forget the pending PIN.
    func setChildPin(token: String, childId: String, pin: String) async throws {
        _ = try await send("POST", "/child/\(childId)/pin", token: token, body: ["pin": pin])
    }

    func unlink(token: String, childId: String) async throws {
        _ = try await send("POST", "/child/\(childId)/unlink", token: token)
    }

    private func send(
        _ method: String,
        _ path: String,
        token: String? = nil,
        body: [String: Any]? = nil,
        rawBody: Data? = nil
    ) async throws -> Data {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw ParentAPIError(status: 0, message: "The server URL is not valid.")
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + path
        guard let url = components.url else {
            throw ParentAPIError(status: 0, message: "The server URL is not valid.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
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
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw ParentAPIError(status: 0, message: "Could not reach the server. Check the connection.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let decoded = try? JSONDecoder().decode(ErrorBody.self, from: data)
            let message = decoded?.error
                ?? "The server answered with an error (\(status))."
            throw ParentAPIError(
                status: status,
                message: message,
                body: data,
                verifyRequired: decoded?.verifyRequired == true
            )
        }
        return data
    }
}
