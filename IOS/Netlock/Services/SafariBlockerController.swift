import Foundation
import SafariServices

/// Talks to the bundled Safari content blocker extension.
enum SafariBlockerController {
    /// Must match the extension target's bundle identifier exactly.
    static let identifier = "com.joshc.Netlock.SafariBlocker"
    /// Bundle identifier of the skin filter Safari web extension.
    static let skinIdentifier = "com.joshc.Netlock.SkinFilter"

    private enum Failure: Error {
        case noState
    }

    /// `nil` means the system has never seen the extension, usually because the
    /// app has not been launched from a build that embedded it yet.
    static func isEnabled() async -> Bool? {
        do {
            let state = try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<SFContentBlockerState, Error>) in
                SFContentBlockerManager.getStateOfContentBlocker(withIdentifier: identifier) { state, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let state {
                        continuation.resume(returning: state)
                    } else {
                        continuation.resume(throwing: Failure.noState)
                    }
                }
            }
            return state.isEnabled
        } catch {
            return nil
        }
    }

    /// Reads whether a Safari web extension is switched on. Returns nil when
    /// the system cannot answer, including on iOS before 26.2.
    static func isExtensionEnabled(identifier: String) async -> Bool? {
        if #available(iOS 26.2, *) {
            do {
                let state = try await SFSafariExtensionManager.stateOfExtension(
                    withIdentifier: identifier
                )
                return state.isEnabled
            } catch {
                return nil
            }
        }
        return nil
    }

    static func reload() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            SFContentBlockerManager.reloadContentBlocker(withIdentifier: identifier) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
}
