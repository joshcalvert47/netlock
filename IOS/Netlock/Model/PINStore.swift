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
    }

    private let service = "com.joshc.Netlock.parentPIN"
    private let account = "parent"
    private let defaults = UserDefaults.standard

    /// Persisted, so quitting the app does not clear the lockout.
    private var failedAttempts: Int {
        get { defaults.integer(forKey: Key.failedAttempts) }
        set { defaults.set(newValue, forKey: Key.failedAttempts) }
    }

    private var lockoutUntil: Date? {
        get { defaults.object(forKey: Key.lockoutUntil) as? Date }
        set { defaults.set(newValue, forKey: Key.lockoutUntil) }
    }

    var isSet: Bool { record() != nil }

    var isLockedOut: Bool {
        guard let lockoutUntil else { return false }
        guard lockoutUntil > .now else {
            self.lockoutUntil = nil
            return false
        }
        return true
    }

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
            return true
        }

        failedAttempts += 1
        if failedAttempts >= 5 {
            lockoutUntil = Date().addingTimeInterval(60)
            failedAttempts = 0
        }
        return false
    }

    func remove() {
        delete()
        failedAttempts = 0
        lockoutUntil = nil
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
    }

    private func delete() {
        SecItemDelete(baseQuery() as CFDictionary)
    }
}
