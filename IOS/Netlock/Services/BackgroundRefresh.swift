import BackgroundTasks
import Foundation

/// A best-effort sweep while the app is closed: re-reads every layer, puts the
/// VPN shields back on anything installed since, re-arms the tunnel's on-demand
/// rule, and reruns the VPN-app scan. iOS decides when this actually runs, so it
/// is a backstop behind the in-app refresh and the 20-second heartbeat.
enum BackgroundRefresh {
    static let identifier = "com.joshc.Netlock.refresh"

    /// Must be called before the app finishes launching.
    @MainActor
    static func register(_ model: ProtectionModel) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }

            let work = Task { @MainActor in
                await model.refresh()
                refresh.setTaskCompleted(success: true)
                schedule()
            }
            refresh.expirationHandler = { work.cancel() }
        }
    }

    static func schedule() {
        schedule(at: Date(timeIntervalSinceNow: 15 * 60))
    }

    /// Asks iOS for a wake-up at a chosen time, such as the end of a borrowed
    /// VPN hour, so the shield can come back while the app is closed.
    static func schedule(at date: Date) {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = date
        try? BGTaskScheduler.shared.submit(request)
    }
}
