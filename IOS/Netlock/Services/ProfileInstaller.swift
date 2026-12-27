import Foundation

/// Links the app to the DNS profile it hands to Safari.
///
/// iOS gives an app no API to install a configuration profile. The app opens
/// the profile URL in Safari; Safari downloads it, and the user approves it in
/// Settings > Profile Downloaded. The profile comes from the family Worker, so
/// the same address that syncs settings serves it.
enum ProfileInstaller {
    static let path = "/profile/netlock-dns.mobileconfig"

    static func installURL(workerURL: String) -> URL? {
        let trimmed = workerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = URL(string: trimmed), let scheme = base.scheme, let host = base.host,
              scheme == "https" || scheme == "http"
        else { return nil }
        return URL(string: path, relativeTo: base)?.absoluteURL
    }
}
