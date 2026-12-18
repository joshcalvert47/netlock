import Foundation
import Observation
import UIKit

/// State for the parent app: the parent token and the list of linked
/// children. Everything shown comes from the server; the app keeps only the
/// token on the phone.
@MainActor
@Observable
final class ParentModel {
    /// The public family server. It is the same for every family.
    static let serverURL = "https://netlock.jcalv.workers.dev"

    private enum Key {
        static let token = "parentToken"
    }

    private let defaults = UserDefaults.standard

    /// The fixed public family server address.
    var workerURL: String { Self.serverURL }
    private(set) var token: String?
    private(set) var children: [ChildRecord] = []
    private(set) var isRefreshing = false
    private(set) var isWorking = false
    var message: String?

    init() {
        token = defaults.string(forKey: Key.token)
    }

    // MARK: - Derived state

    var api: ParentAPI? {
        ParentAPI(urlString: workerURL)
    }

    var hasServer: Bool {
        api != nil
    }

    var isPaired: Bool {
        token != nil
    }

    func child(_ id: String) -> ChildRecord? {
        children.first { $0.childId == id }
    }

    /// Forgets this parent phone. Children stay linked on the server until
    /// they are unlinked from the child phone or paired again.
    func disconnect() {
        token = nil
        children = []
        defaults.removeObject(forKey: Key.token)
    }

    // MARK: - Pairing

    /// Claims a code shown on a child phone. The first claim creates the family
    /// and returns a token; later claims add more children to the same family.
    func claim(code: String, parentName: String) async -> Bool {
        guard let api else {
            message = "The family server address is not valid."
            return false
        }
        let cleaned = code.uppercased().filter { $0.isLetter || $0.isNumber }
        guard cleaned.count == 8 else {
            message = "Enter the 8-character code shown on the child phone."
            return false
        }
        let name = parentName.trimmingCharacters(in: .whitespacesAndNewlines)
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await api.claim(
                code: cleaned,
                parentName: name.isEmpty ? UIDevice.current.name : name,
                token: token
            )
            token = response.token
            defaults.set(response.token, forKey: Key.token)
            if let list = response.children {
                children = list
            } else if let child = response.child {
                children.append(child)
            }
            message = nil
            return true
        } catch {
            handle(error)
            return false
        }
    }

    // MARK: - Reading and writing

    func refresh() async {
        guard let api, let token else { return }
        if isRefreshing { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            children = try await api.children(token: token)
        } catch {
            handle(error)
        }
    }

    /// Sends the full settings record for one child and stores the version the
    /// server returns.
    @discardableResult
    func updateSettings(childId: String, settings: ChildSettings) async -> ChildSettings? {
        guard let api, let token else { return nil }
        isWorking = true
        defer { isWorking = false }
        do {
            let saved = try await api.updateSettings(token: token, childId: childId, settings: settings)
            replace(childId) { $0.settings = saved }
            message = nil
            return saved
        } catch {
            handle(error)
            return nil
        }
    }

    @discardableResult
    func rename(childId: String, name: String) async -> Bool {
        guard let api, let token else { return false }
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            message = "Enter a name for this child."
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let saved = try await api.rename(token: token, childId: childId, name: cleaned)
            replace(childId) { $0.name = saved }
            message = nil
            return true
        } catch {
            handle(error)
            return false
        }
    }

    @discardableResult
    func unlink(childId: String) async -> Bool {
        guard let api, let token else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.unlink(token: token, childId: childId)
            children.removeAll { $0.childId == childId }
            message = nil
            return true
        } catch {
            handle(error)
            return false
        }
    }

    // MARK: - Helpers

    private func replace(_ childId: String, _ change: (inout ChildRecord) -> Void) {
        guard let index = children.firstIndex(where: { $0.childId == childId }) else { return }
        change(&children[index])
    }

    private func handle(_ error: Error) {
        if let apiError = error as? ParentAPIError, apiError.status == 401 {
            disconnect()
            message = "The parent link expired. Add a child again to get a new link."
            return
        }
        message = error.localizedDescription
    }
}
