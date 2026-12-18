import BackgroundTasks
import Foundation

/// A best-effort refresh while the parent app is closed, so the parent phone
/// can still find out that a child phone changed something and raise a local
/// notification. iOS decides when this runs.
enum ParentBackgroundRefresh {
    static let identifier = "com.joshc.Netlock.Parent.refresh"

    /// Must be called before the app finishes launching.
    @MainActor
    static func register(_ model: ParentModel) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }

            let work = Task { @MainActor in
                await model.refresh(silent: true)
                refresh.setTaskCompleted(success: true)
                schedule()
            }
            refresh.expirationHandler = { work.cancel() }
        }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
