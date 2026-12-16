import CryptoKit
import Foundation
import Security

/// Time-based one-time codes (RFC 6238) for the parent's authenticator app.
///
/// A six-digit code from Google Authenticator, Authy or another TOTP app can
/// clear the parent PIN when it has been forgotten. The secret is 160 random
/// bits, shown as Base32 text and as an `otpauth://` link. Same algorithm as
/// the Android app's `Totp.kt`.
enum Totp {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
    private static let period: TimeInterval = 30
    private static let digits = 6
    private static let modulus = 1_000_000

    /// A new Base32 secret from 20 random bytes, which is 32 characters.
    static func newSecret() -> String {
        var bytes = [UInt8](repeating: 0, count: 20)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return encode(Data(bytes))
    }

    /// The link an authenticator app reads.
    static func uri(secret: String, account: String = "parent") -> String {
        "otpauth://totp/Netlock:\(account)?secret=\(secret)&issuer=Netlock" +
            "&algorithm=SHA1&digits=6&period=30"
    }

    /// The code for one moment, or nil when the secret is not valid Base32.
    static func code(secret: String, millis: Int64) -> String? {
        guard let key = decode(secret), !key.isEmpty else { return nil }
        let counter = UInt64(max(0, millis / 1000 / Int64(period)))
        var message = Data()
        for index in (0..<8).reversed() {
            message.append(UInt8((counter >> (UInt64(index) * 8)) & 0xFF))
        }
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: message, using: SymmetricKey(data: key))
        let hash = Array(mac)
        let offset = Int(hash[hash.count - 1] & 0x0F)
        let binary = (UInt32(hash[offset] & 0x7F) << 24)
            | (UInt32(hash[offset + 1]) << 16)
            | (UInt32(hash[offset + 2]) << 8)
            | UInt32(hash[offset + 3])
        return String(format: "%06u", binary % UInt32(modulus))
    }

    /// True when the code matches the previous, current or next step.
    static func verify(secret: String, code: String, now: Date = .now) -> Bool {
        let entered = code.filter(\.isNumber)
        guard entered.count == digits else { return false }
        let step = Int64(now.timeIntervalSince1970 / period)
        for offset in -1...1 {
            let millis = (step + Int64(offset)) * Int64(period) * 1000
            if let candidate = self.code(secret: secret, millis: millis), candidate == entered {
                return true
            }
        }
        return false
    }

    private static func encode(_ bytes: Data) -> String {
        var out = ""
        var buffer = 0
        var bits = 0
        for byte in bytes {
            buffer = (buffer << 8) | Int(byte)
            bits += 8
            while bits >= 5 {
                out.append(alphabet[(buffer >> (bits - 5)) & 0x1F])
                bits -= 5
            }
        }
        if bits > 0 {
            out.append(alphabet[(buffer << (5 - bits)) & 0x1F])
        }
        return out
    }

    private static func decode(_ text: String) -> Data? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .uppercased()
        guard !cleaned.isEmpty else { return nil }
        var out = Data()
        var buffer = 0
        var bits = 0
        for char in cleaned {
            guard let value = alphabet.firstIndex(of: char) else { return nil }
            buffer = (buffer << 5) | value
            bits += 5
            if bits >= 8 {
                out.append(UInt8((buffer >> (bits - 8)) & 0xFF))
                bits -= 8
            }
        }
        return out
    }
}
