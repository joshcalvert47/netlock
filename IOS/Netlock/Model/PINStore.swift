import CryptoKit
import Foundation
import Security

/// The parent PIN that guards turning protection off.
///
/// Only a salted SHA-256 hash is stored, in the keychain, marked
/// `WhenUnlockedThisDeviceOnly` so it never leaves the device. Five wrong
/// attempts lock entry for a minute.
@MainActor
final class PINStore {
    static let shared = PINStore()

    enum PINError: Error {
        case keychain(OSStatus)
    }

    private struct Record: Codable {
        let salt: String
        let hash: String
    }

    private enum Key {
        static let failedAttempts = "pinFailedAttempts"
        static let lockoutUntil = "pinLockoutUntil"
        static let lockoutLevel = "pinLockoutLevel"
        /// The same salted hash kept in UserDefaults. An app update can hand
        /// the keychain item a new access group, which makes it unreadable; the
        /// copy here lets the PIN survive that and be put back in the keychain.
        static let backup = "pinRecordBackup"
        /// Authenticator recovery: a Base32 secret and its own attempt counter.
        static let recoverySecret = "pinRecoverySecret"
        static let recoveryFailed = "pinRecoveryFailed"
        static let recoveryUntil = "pinRecoveryUntil"
    }

    /// Each run of five wrong attempts waits longer than the one before it, so
    /// a six-digit PIN cannot be walked through in an afternoon.
    private static let lockoutDurations: [TimeInterval] = [60, 300, 900, 3_600]

    private let service = "com.joshc.Netlock.parentPIN"
    private let account = "parent"
    private let defaults = UserDefaults.standard

    /// The keychain round trip is a few dozen milliseconds, which lands right
    /// on the last digit of the PIN as a visible pause. Read it once and keep
    /// the copy until something writes.
    private var loaded = false
    private var cachedRecord: Record?

    /// Persisted, so quitting the app does not clear the lockout.
    private var failedAttempts: Int {
        get { defaults.integer(forKey: Key.failedAttempts) }
        set { defaults.set(newValue, forKey: Key.failedAttempts) }
    }

    private var lockoutUntil: Date? {
        get { defaults.object(forKey: Key.lockoutUntil) as? Date }
        set { defaults.set(newValue, forKey: Key.lockoutUntil) }
    }

    private var lockoutLevel: Int {
        get { defaults.integer(forKey: Key.lockoutLevel) }
        set { defaults.set(newValue, forKey: Key.lockoutLevel) }
    }

    var isSet: Bool { record() != nil }

    /// Seconds left on a lockout, rounded up. Reading it also clears an expired
    /// lockout, so the pad re-enables at the real expiry rather than after a
    /// fixed minute — the later attempts wait 5, 15 and 60 minutes.
    var lockoutRemaining: TimeInterval {
        guard let lockoutUntil, lockoutUntil > .now else {
            self.lockoutUntil = nil
            return 0
        }
        return lockoutUntil.timeIntervalSinceNow
    }

    var isLockedOut: Bool { lockoutRemaining > 0 }

    /// Stores a new PIN, replacing any existing one.
    @discardableResult
    func save(_ pin: String) -> Bool {
        let salt = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        let record = Record(
            salt: salt.base64EncodedString(),
            hash: digest(pin, salt: salt).base64EncodedString()
        )
        guard let data = try? JSONEncoder().encode(record) else { return false }
        // Write the fallback first so a failed keychain write cannot lose the
        // PIN, then put the same bytes in the keychain.
        defaults.set(data, forKey: Key.backup)
        try? write(data)
        failedAttempts = 0
        lockoutUntil = nil
        lockoutLevel = 0
        return true
    }

    func verify(_ pin: String) -> Bool {
        guard !isLockedOut,
              let record = record(),
              let salt = Data(base64Encoded: record.salt),
              let stored = Data(base64Encoded: record.hash)
        else { return false }

        if constantTimeEqual(digest(pin, salt: salt), stored) {
            failedAttempts = 0
            lockoutUntil = nil
            lockoutLevel = 0
            return true
        }

        failedAttempts += 1
        if failedAttempts >= 5 {
            let duration = Self.lockoutDurations[min(lockoutLevel, Self.lockoutDurations.count - 1)]
            lockoutLevel += 1
            lockoutUntil = Date().addingTimeInterval(duration)
            failedAttempts = 0
        }
        return false
    }

    func remove() {
        delete()
        failedAttempts = 0
        lockoutUntil = nil
        lockoutLevel = 0
    }

    // MARK: - Authenticator recovery

    var hasRecovery: Bool { defaults.string(forKey: Key.recoverySecret) != nil }

    var recoverySecret: String? { defaults.string(forKey: Key.recoverySecret) }

    /// Turns on recovery, and clears any half-finished attempts.
    func enableRecovery(_ secret: String) {
        defaults.set(secret, forKey: Key.recoverySecret)
        defaults.set(0, forKey: Key.recoveryFailed)
        defaults.removeObject(forKey: Key.recoveryUntil)
    }

    func clearRecovery() {
        defaults.removeObject(forKey: Key.recoverySecret)
        defaults.removeObject(forKey: Key.recoveryFailed)
        defaults.removeObject(forKey: Key.recoveryUntil)
    }

    /// Seconds left on a recovery lockout, or 0.
    var recoveryLockoutRemaining: TimeInterval {
        guard let until = defaults.object(forKey: Key.recoveryUntil) as? Date,
              until > .now
        else {
            defaults.removeObject(forKey: Key.recoveryUntil)
            return 0
        }
        return until.timeIntervalSinceNow
    }

    /// Clears the PIN with a code from the parent's authenticator app. Works
    /// while the PIN itself is locked out, otherwise a parent could be shut
    /// out. Five wrong codes lock recovery on their own for a minute.
    func recoverWithCode(_ code: String) -> Bool {
        guard recoveryLockoutRemaining <= 0, let secret = recoverySecret else { return false }

        guard Totp.verify(secret: secret, code: code) else {
            let fails = defaults.integer(forKey: Key.recoveryFailed) + 1
            if fails >= 5 {
                defaults.set(0, forKey: Key.recoveryFailed)
                defaults.set(Date().addingTimeInterval(60), forKey: Key.recoveryUntil)
            } else {
                defaults.set(fails, forKey: Key.recoveryFailed)
            }
            return false
        }

        remove()
        clearRecovery()
        return true
    }

    // MARK: - Private

    private func digest(_ pin: String, salt: Data) -> Data {
        Data(SHA256.hash(data: salt + Data(pin.utf8)))
    }

    private func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for (left, right) in zip(lhs, rhs) {
            difference |= left ^ right
        }
        return difference == 0
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private func record() -> Record? {
        if loaded { return cachedRecord }
        loaded = true

        if let record = readRecord() {
            cachedRecord = record
            return record
        }

        // The keychain item is gone, but the copy from a previous version is
        // still here: use it and put it back in the keychain.
        guard let data = defaults.data(forKey: Key.backup),
              let record = try? JSONDecoder().decode(Record.self, from: data)
        else {
            cachedRecord = nil
            return nil
        }
        cachedRecord = record
        try? write(data)
        return record
    }

    private func readRecord() -> Record? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data
        else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    private func write(_ data: Data) throws {
        // Only the keychain item is replaced here: the UserDefaults copy is the
        // fallback and must stay until the new item is in place.
        SecItemDelete(baseQuery() as CFDictionary)
        var attributes = baseQuery()
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw PINError.keychain(status) }
        // Read the saved item back on next use; it is the source of truth.
        loaded = false
    }

    private func delete() {
        SecItemDelete(baseQuery() as CFDictionary)
        defaults.removeObject(forKey: Key.backup)
        loaded = true
        cachedRecord = nil
    }

}
