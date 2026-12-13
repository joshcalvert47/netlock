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
        do {
            try write(data)
            failedAttempts = 0
            lockoutUntil = nil
            lockoutLevel = 0
            return true
        } catch {
            return false
        }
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
        cachedRecord = readRecord()
        return cachedRecord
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
        delete()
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
        loaded = true
        cachedRecord = nil
    }
}
