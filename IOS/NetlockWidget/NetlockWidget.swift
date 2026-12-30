import SwiftUI
import WidgetKit

/// The home screen and Lock Screen widget: protection status, today's blocked
/// count, the daily limit and the time left on a pause. The app writes the
/// state to the App Group on every refresh and after a pause or resume.
struct WidgetEntry: TimelineEntry {
    let date: Date
    let status: String
    let blockedToday: Int
    let updatedAt: Date?
    let dailyLimit: Int
    let limitReached: Bool
    let pausedUntil: Date?

    var isProtected: Bool {
        status == "Protected"
    }

    /// True while a restriction pause is running at the entry's date.
    var isPaused: Bool {
        guard let until = pausedUntil else { return false }
        return until > date
    }

    /// "25 min left", "2 h 10 min left", or "Until you resume" for a pause with
    /// no real end. Nil when no pause is running.
    var pauseLabel: String? {
        guard let until = pausedUntil, until > date else { return nil }
        let seconds = until.timeIntervalSince(date)
        if seconds > 30 * 86_400 { return "Until you resume" }
        let minutes = max(1, Int((seconds / 60).rounded(.up)))
        if minutes >= 60 { return "\(minutes / 60) h \(minutes % 60) min left" }
        return "\(minutes) min left"
    }

    /// Short word for the circular accessory view.
    var shortStatus: String {
        if isPaused { return "Paused" }
        if isProtected { return "On" }
        if status == "Off" || status == "Protection off" { return "Off" }
        return "Check"
    }
}

struct NetlockWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry {
        WidgetEntry(
            date: .now,
            status: "Protected",
            blockedToday: 0,
            updatedAt: .now,
            dailyLimit: 60,
            limitReached: false,
            pausedUntil: nil
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (WidgetEntry) -> Void) {
        completion(currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetEntry>) -> Void) {
        let entry = currentEntry()
        let now = Date()
        // Redraw at the next pause end, the next midnight, or in 30 minutes,
        // whichever comes first.
        var next = now.addingTimeInterval(30 * 60)
        if let until = entry.pausedUntil, until > now, until < next {
            next = until
        }
        let calendar = Calendar.current
        if let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
           midnight < next {
            next = midnight
        }
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func currentEntry() -> WidgetEntry {
        WidgetEntry(
            date: .now,
            status: NetlockShared.widgetStatus,
            blockedToday: NetlockShared.widgetBlockedToday,
            updatedAt: NetlockShared.widgetUpdatedAt,
            dailyLimit: NetlockShared.widgetDailyLimit,
            limitReached: NetlockShared.widgetLimitReached,
            pausedUntil: NetlockShared.widgetPausedUntil
        )
    }
}

struct NetlockWidgetEntryView: View {
    var entry: WidgetEntry
    @Environment(\.widgetFamily) private var family

    private var statusColor: Color {
        if entry.isPaused { return .orange }
        return entry.isProtected ? Color.accentColor : Color.orange
    }

    private var statusSymbol: String {
        if entry.isPaused { return "pause.circle.fill" }
        return entry.isProtected ? "shield.lefthalf.filled" : "exclamationmark.shield.fill"
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            inlineView
        case .accessoryCircular:
            circularView
        case .accessoryRectangular:
            rectangularView
        default:
            fullView
        }
    }

    // MARK: - Home screen

    private var fullView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: statusSymbol)
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(statusColor)
                Text("Netlock")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if let updated = entry.updatedAt {
                    Text(updated.formatted(date: .omitted, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Text(entry.status)
                .font(.headline.bold())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            if let pause = entry.pauseLabel {
                Label("Paused: \(pause)", systemImage: "pause.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else if entry.dailyLimit > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "hourglass")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(entry.limitReached ? Color.orange : Color.secondary)
                    Text(entry.limitReached ? "Daily limit reached" : "Daily limit: \(entry.dailyLimit) min")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(entry.limitReached ? Color.orange : Color.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }

            Spacer(minLength: 0)

            Text("\(entry.blockedToday) blocked today")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            if entry.updatedAt == nil {
                Text("Open Netlock")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) {
            Color(.systemBackground)
        }
    }

    // MARK: - Lock Screen

    private var inlineView: some View {
        Text(inlineText)
    }

    private var inlineText: String {
        if let pause = entry.pauseLabel {
            return "Netlock paused: \(pause)"
        }
        if entry.isProtected { return "Netlock protected" }
        return "Netlock: \(entry.status)"
    }

    private var circularView: some View {
        VStack(spacing: 2) {
            Image(systemName: statusSymbol)
                .font(.system(.title3, weight: .bold))
                .foregroundStyle(statusColor)
                .widgetAccentable()
            Text(entry.shortStatus)
                .font(.system(.caption2, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .containerBackground(for: .widget) {
            Color.clear
        }
    }

    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: statusSymbol)
                    .font(.system(.caption, weight: .bold))
                    .foregroundStyle(statusColor)
                    .widgetAccentable()
                Text(entry.status)
                    .font(.system(.headline, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if let pause = entry.pauseLabel {
                Text("Paused: \(pause)")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else if entry.dailyLimit > 0 {
                Text(entry.limitReached ? "Daily limit reached" : "Daily limit: \(entry.dailyLimit) min")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(entry.limitReached ? .orange : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                Text("\(entry.blockedToday) blocked today")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {
            Color.clear
        }
    }
}

@main
struct NetlockWidgetBundle: WidgetBundle {
    var body: some Widget {
        NetlockWidget()
    }
}

struct NetlockWidget: Widget {
    let kind = "NetlockWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NetlockWidgetProvider()) { entry in
            NetlockWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Netlock")
        .description("Protection status, daily limit and blocked count.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
        ])
    }
}
