import Foundation

/// The one place the app and its two extensions can all read and write.
///
/// Without this, a takeover that happens while Netlock is suspended is invisible
/// until the app next launches, and the DeviceActivity extension cannot tell
/// what the app decided. Everything here is device-local: an App Group container,
/// nothing sent anywhere.
enum NetlockShared {
    /// Must match the App Group enabled on all three App IDs.
    static let appGroupID = "group.com.joshc.Netlock"

    static let defaults: UserDefaults = UserDefaults(suiteName: appGroupID) ?? .standard

    enum Key {
        static let events = "netlock.events"
        static let lockdownArmedAt = "netlock.lockdownArmedAt"
        static let lockdownReason = "netlock.lockdownReason"
        static let essentialsOn = "netlock.essentialsOn"
        static let paused = "netlock.paused"
    }

    // MARK: - Pause

    /// The parent handed the VPN slot to another app on purpose. The extension
    /// reads this in `stopTunnel` so a deliberate stop does not arm the
    /// dead-man switch.
    static var isPaused: Bool {
        defaults.bool(forKey: Key.paused)
    }

    static func setPaused(_ paused: Bool) {
        defaults.set(paused, forKey: Key.paused)
    }

    // MARK: - Essentials

    /// Kept usable while the dead-man switch is on, so an outage never leaves a
    /// child unable to call home. Browsers are deliberately absent.
    static let essentialBundleIDs = [
        "com.apple.mobilephone",   // Phone
        "com.apple.facetime",      // FaceTime
        "com.apple.MobileSMS",     // Messages
    ]

    /// On unless a parent turned it off on the Screen Time tab.
    static var essentialsOn: Bool {
        defaults.object(forKey: Key.essentialsOn) as? Bool ?? true
    }

    static func setEssentialsOn(_ on: Bool) {
        defaults.set(on, forKey: Key.essentialsOn)
    }

    static var exemptBundleIDs: [String] {
        essentialsOn ? essentialBundleIDs : []
    }

    // MARK: - Event log

    /// Stored as property-list dictionaries rather than Codable so the same file
    /// compiles for the app (MainActor by default) and the extensions (not).
    private static func rawEvents() -> [[String: Any]] {
        defaults.array(forKey: Key.events) as? [[String: Any]] ?? []
    }

    struct Event {
        let date: Date
        let kind: String
        let detail: String
    }

    static func log(_ kind: String, _ detail: String) {
        var stored = rawEvents()
        stored.insert(["date": Date(), "kind": kind, "detail": detail], at: 0)
        if stored.count > 50 {
            stored.removeLast(stored.count - 50)
        }
        defaults.set(stored, forKey: Key.events)
    }

    static func events(limit: Int = 20) -> [Event] {
        rawEvents().prefix(limit).compactMap { entry in
            guard let date = entry["date"] as? Date,
                  let detail = entry["detail"] as? String else { return nil }
            return Event(date: date, kind: entry["kind"] as? String ?? "", detail: detail)
        }
    }

    static func clearEvents() {
        defaults.removeObject(forKey: Key.events)
    }

    // MARK: - Lockdown marker

    /// Written by whichever side arms the lock — the app, or the VPN extension
    /// when iOS stops the tunnel with Netlock suspended — so the app can say
    /// when protection went down and why.
    static func markLockdownArmed(reason: String) {
        defaults.set(Date(), forKey: Key.lockdownArmedAt)
        defaults.set(reason, forKey: Key.lockdownReason)
        log("lockdown", reason)
    }

    static func clearLockdownMark() {
        defaults.removeObject(forKey: Key.lockdownArmedAt)
        defaults.removeObject(forKey: Key.lockdownReason)
    }

    static var lockdownArmedAt: Date? {
        defaults.object(forKey: Key.lockdownArmedAt) as? Date
    }

    static var lockdownReason: String? {
        defaults.string(forKey: Key.lockdownReason)
    }
}
