import Foundation
import Security

/// Links the app to the DNS profile it hands to Safari.
///
/// iOS gives an app no API to install a configuration profile. The app opens
/// the profile URL in Safari; Safari downloads it, and the user approves it in
/// Settings > Profile Downloaded. The profile comes from the family Worker, so
/// the same address that syncs settings serves it.
///
/// The profile URL carries a random token for this phone. The app sends its
/// blocked sites, blocked words and allowed sites to the Worker under the same
/// token, and the profile points at the Worker's own DNS endpoint. That way the
/// profile blocks the same custom rules the filter VPN does, with no VPN.
enum ProfileInstaller {
    static let path = "/profile/netlock-dns.mobileconfig"
    static let rulesPath = "/profile/rules"
    private static let tokenKey = "profileRulesToken"

    /// Random id for this phone's rule set. Created once and kept.
    static var rulesToken: String {
        if let stored = UserDefaults.standard.string(forKey: tokenKey), isValidToken(stored) {
            return stored
        }
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(token, forKey: tokenKey)
        return token
    }

    private static func isValidToken(_ value: String) -> Bool {
        value.count >= 32 && value.count <= 64 && value.allSatisfy(\.isHexDigit)
    }

    static func installURL(workerURL: String, token: String? = nil) -> URL? {
        let trimmed = workerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = URL(string: trimmed), let scheme = base.scheme, let host = base.host,
              scheme == "https" || scheme == "http"
        else { return nil }
        guard var url = URL(string: path, relativeTo: base)?.absoluteURL else { return nil }
        url.append(queryItems: [URLQueryItem(name: "t", value: token ?? rulesToken)])
        return url
    }

    /// Sends this phone's custom rules to the Worker. The profile resolves
    /// through the Worker, so these rules apply without the VPN. Failure is
    /// silent: the profile still blocks adult sites through the resolver.
    static func syncRules(
        workerURL: String,
        domains: [String],
        keywords: [String],
        allowedSites: [[String: Any]]
    ) async {
        let trimmed = workerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = URL(string: trimmed), base.scheme == "https" || base.scheme == "http",
              let url = URL(string: rulesPath, relativeTo: base)?.absoluteURL
        else { return }
        let body: [String: Any] = [
            "token": rulesToken,
            "domains": domains,
            "keywords": keywords,
            "allowedSites": allowedSites,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = data
        _ = try? await URLSession.shared.data(for: request)
    }
}
