import DeviceActivity
import Foundation

/// Registers the repeating windows the DeviceActivity monitor runs in. iOS
/// allows 20 activities per app, so the day is split into twelve two-hour
/// windows: each boundary hands the monitor a chance to put the VPN shields
/// back, whether or not Netlock has been opened.
enum ActivitySchedule {
    private static let windowLength = 2

    @MainActor
    static func start() {
        let center = DeviceActivityCenter()
        let running = Set(center.activities)

        for hour in stride(from: 0, to: 24, by: windowLength) {
            let name = DeviceActivityName("netlock.shields.\(hour)")
            guard !running.contains(name) else { continue }

            let end = hour + windowLength >= 24
                ? DateComponents(hour: 23, minute: 59)
                : DateComponents(hour: hour + windowLength, minute: 0)
            let schedule = DeviceActivitySchedule(
                intervalStart: DateComponents(hour: hour, minute: 0),
                intervalEnd: end,
                repeats: true
            )
            try? center.startMonitoring(name, during: schedule)
        }
    }
}
