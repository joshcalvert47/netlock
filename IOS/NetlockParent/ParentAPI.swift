import Foundation

/// A site a parent allowed, with an optional end time in milliseconds since
/// 1970. `until` nil means always. Matches the Worker's JSON shape.
struct AllowedSite: Codable, Equatable, Hashable, Identifiable {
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

/// The settings a parent phone can change on one child phone.
struct ChildSettings: Codable, Equatable {
    var adultFilter: Bool
    var skinMask: Bool
    var filterVpn: Bool
    var safeSearch: Bool
    var sites: [String]
    var allow: [AllowedSite]
    var keywords: [String]
    var blockedApps: [String]
    var appsLocked: Bool
    var appLimits: [ParentAppLimit]
    var scheduleOn: Bool
    var scheduleStart: Int
    var scheduleEnd: Int
    var scheduleApps: [String]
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
        skinMask: Bool,
        filterVpn: Bool,
        safeSearch: Bool,
        sites: [String],
        allow: [AllowedSite],
        keywords: [String],
        blockedApps: [String],
        appsLocked: Bool,
        appLimits: [ParentAppLimit],
        scheduleOn: Bool,
        scheduleStart: Int,
        scheduleEnd: Int,
        scheduleApps: [String],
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
        filterVpn = try c.decodeIfPresent(Bool.self, forKey: .filterVpn) ?? true
        safeSearch = try c.decodeIfPresent(Bool.self, forKey: .safeSearch) ?? true
        sites = try c.decodeIfPresent([String].self, forKey: .sites) ?? []
        allow = try c.decodeIfPresent([AllowedSite].self, forKey: .allow) ?? []
        keywords = try c.decodeIfPresent([String].self, forKey: .keywords) ?? []
        blockedApps = try c.decodeIfPresent([String].self, forKey: .blockedApps) ?? []
        appsLocked = try c.decodeIfPresent(Bool.self, forKey: .appsLocked) ?? false
        appLimits = try c.decodeIfPresent([ParentAppLimit].self, forKey: .appLimits) ?? []
        scheduleOn = try c.decodeIfPresent(Bool.self, forKey: .scheduleOn) ?? false
        scheduleStart = try c.decodeIfPresent(Int.self, forKey: .scheduleStart) ?? 21 * 60
        scheduleEnd = try c.decodeIfPresent(Int.self, forKey: .scheduleEnd) ?? 7 * 60
        scheduleApps = try c.decodeIfPresent([String].self, forKey: .scheduleApps) ?? []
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

/// One thing the child phone reported to the parent: a change done on the child
/// phone, a wrong PIN, or protection trouble.
struct ChildEvent: Codable, Equatable, Identifiable {
    let id: String
    let kind: String
    let detail: String
    let at: Double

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

    var id: String { childId }

    var eventList: [ChildEvent] { events ?? [] }

    var requestList: [ChildRequest] { requests ?? [] }

    var openRequestList: [ChildRequest] { requestList.filter(\.isOpen) }

    var installedAppList: [InstalledApp] { installedApps ?? [] }

    var reportedDeviceName: String {
        let value = (deviceName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? name : value
    }

    var deviceText: String {
        let platformName: String
        switch platform {
        case "ios": platformName = "iPhone"
        case "android": platformName = "Android"
        default: platformName = "Phone"
        }
        let device = reportedDeviceName
        if let model, !model.isEmpty { return "\(device) · \(model)" }
        return device.isEmpty ? platformName : device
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

struct ChildrenResponse: Codable {
    let familyId: String?
    let expiresAt: Double?
    let renewSoon: Bool?
    let children: [ChildRecord]
}

struct InviteResponse: Codable {
    let code: String
    let expiresIn: Int
}

struct JoinResponse: Codable {
    let token: String
    let expiresAt: Double?
    let familyId: String?
    let children: [ChildRecord]?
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
}

struct ParentAPIError: LocalizedError {
    let status: Int
    let message: String
    /// Raw answer body, so callers can read a 409 that carries fresh settings.
    let body: Data?

    init(status: Int, message: String, body: Data? = nil) {
        self.status = status
        self.message = message
        self.body = body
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

    func claim(code: String, parentName: String, token: String?) async throws -> ClaimResponse {
        let body: [String: Any] = [
            "code": code,
            "parentName": parentName,
        ]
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

    func invite(token: String) async throws -> InviteResponse {
        let data = try await send("POST", "/family/invite", token: token)
        return try JSONDecoder().decode(InviteResponse.self, from: data)
    }

    func join(code: String, parentName: String) async throws -> JoinResponse {
        let data = try await send("POST", "/family/join", body: ["code": code, "parentName": parentName])
        return try JSONDecoder().decode(JoinResponse.self, from: data)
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

    func updateSettings(token: String, childId: String, settings: ChildSettings) async throws -> ChildSettings {
        let body = try JSONEncoder().encode(settings)
        let data = try await send("POST", "/child/\(childId)/settings", token: token, rawBody: body)
        return try JSONDecoder().decode(SettingsResponse.self, from: data).settings
    }

    func rename(token: String, childId: String, name: String) async throws -> String {
        let data = try await send("POST", "/child/\(childId)/name", token: token, body: ["name": name])
        return try JSONDecoder().decode(NameResponse.self, from: data).name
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
            throw ParentAPIError(status: 0, message: "The family server URL is not valid.")
        }
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + path
        guard let url = components.url else {
            throw ParentAPIError(status: 0, message: "The family server URL is not valid.")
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
            throw ParentAPIError(status: 0, message: "Could not reach the family server. Check the connection.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
                ?? "The family server answered with an error (\(status))."
            throw ParentAPIError(status: status, message: message, body: data)
        }
        return data
    }
}
