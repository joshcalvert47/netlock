import Foundation
import Observation
import UIKit

/// One alert row: an event with the child it came from.
struct ChildAlert: Identifiable, Equatable {
    let id: String
    let child: ChildRecord
    let event: ChildEvent
}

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
        static let acceptedRequests = "acceptedRequests"
        static func seen(_ childId: String) -> String { "seenEvents.\(childId)" }
        static func viewed(_ childId: String) -> String { "viewedEvents.\(childId)" }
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
        ParentNotifier.requestAuthorization()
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
            for child in children {
                seedSeenIfNeeded(child)
            }
            message = nil
            return true
        } catch is CancellationError {
            return false
        } catch {
            handle(error)
            return false
        }
    }

    // MARK: - Reading and writing

    /// Pulls the child list. A failed refresh never pops up an error while the
    /// last list is still shown: the server can be briefly busy while a change
    /// has already gone through. Only the first load shows the error.
    func refresh(silent: Bool = false) async {
        guard let api, let token else { return }
        if isRefreshing { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let fetched = try await api.children(token: token)
            handleChildEvents(fetched)
            children = fetched
        } catch is CancellationError {
            return
        } catch {
            if let apiError = error as? ParentAPIError, apiError.status == 401 {
                handle(error)
                return
            }
            if !silent, children.isEmpty {
                message = error.localizedDescription
            }
        }
    }

    // MARK: - Child alerts

    /// Every child event, newest first, for the alerts tab.
    var alerts: [ChildAlert] {
        children
            .flatMap { child in
                child.eventList.map { event in
                    ChildAlert(id: event.id, child: child, event: event)
                }
            }
            .sorted { $0.event.at > $1.event.at }
    }

    /// Checks a child request from the parent side: the request row shows as
    /// accepted and stays that way.
    func isAccepted(_ eventId: String) -> Bool {
        let ids = defaults.stringArray(forKey: Key.acceptedRequests) ?? []
        return ids.contains(eventId)
    }

    func acceptRequest(_ eventId: String) {
        var ids = defaults.stringArray(forKey: Key.acceptedRequests) ?? []
        guard !ids.contains(eventId) else { return }
        ids.append(eventId)
        defaults.set(Array(ids.suffix(60)), forKey: Key.acceptedRequests)
    }

    /// True when a child has an event this phone has not shown before.
    func hasUnseenEvents(_ child: ChildRecord) -> Bool {
        let viewed = Set(defaults.stringArray(forKey: Key.viewed(child.childId)) ?? [])
        return child.eventList.contains { !viewed.contains($0.id) }
    }

    /// Marks every event on every child as viewed, so the alerts badge clears.
    func markAllViewed() {
        for child in children {
            markViewed(childId: child.childId)
        }
    }

    func markViewed(childId: String) {
        guard let child = child(childId) else { return }
        store(child.eventList.map(\.id), key: Key.viewed(childId))
    }

    /// First time this phone sees a child: record the events already there
    /// without raising a stack of old notifications.
    private func seedSeenIfNeeded(_ child: ChildRecord) {
        let key = Key.seen(child.childId)
        guard defaults.stringArray(forKey: key) == nil else { return }
        let ids = child.eventList.map(\.id)
        store(ids, key: key)
        store(ids, key: Key.viewed(child.childId))
    }

    /// Raises one local notification for each event this phone has not seen.
    private func handleChildEvents(_ list: [ChildRecord]) {
        for child in list {
            let key = Key.seen(child.childId)
            guard let stored = defaults.stringArray(forKey: key) else {
                seedSeenIfNeeded(child)
                continue
            }
            let seen = Set(stored)
            let fresh = child.eventList.filter { !seen.contains($0.id) }.sorted { $0.at < $1.at }
            guard !fresh.isEmpty else { continue }
            var updated = stored
            for event in fresh {
                ParentNotifier.post(
                    title: "\(child.name): \(event.title)",
                    body: event.detail,
                    childId: child.childId,
                    eventId: event.id,
                    isRequest: event.kind == "request"
                )
                updated.append(event.id)
            }
            store(updated, key: key)
        }
    }

    private func store(_ ids: [String], key: String) {
        // Keep only the newest 60 ids so the list never grows forever.
        let trimmed = Array(ids.suffix(60))
        defaults.set(trimmed, forKey: key)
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
        } catch is CancellationError {
            return nil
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
        } catch is CancellationError {
            return false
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
        } catch is CancellationError {
            return false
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
