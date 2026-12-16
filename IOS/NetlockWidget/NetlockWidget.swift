import SwiftUI
import WidgetKit

/// The home screen widget: protection status and today's blocked count, read
/// from the App Group that the app writes on every refresh.
struct WidgetEntry: TimelineEntry {
    let date: Date
    let status: String
    let blockedToday: Int
    let updatedAt: Date?
}

struct NetlockWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry {
        WidgetEntry(date: .now, status: "Protected", blockedToday: 0, updatedAt: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (WidgetEntry) -> Void) {
        completion(currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetEntry>) -> Void) {
        let entry = currentEntry()
        let next = Date().addingTimeInterval(30 * 60)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func currentEntry() -> WidgetEntry {
        WidgetEntry(
            date: .now,
            status: NetlockShared.widgetStatus,
            blockedToday: NetlockShared.widgetBlockedToday,
            updatedAt: NetlockShared.widgetUpdatedAt
        )
    }
}

struct NetlockWidgetEntryView: View {
    var entry: WidgetEntry

    private var isProtected: Bool {
        entry.status == "Protected"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(isProtected ? Color.accentColor : Color.orange)
                Text("Netlock")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }

            Text(entry.status)
                .font(.headline.bold())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text("\(entry.blockedToday) blocked today")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 0)

            Text(entry.updatedAt.map { $0.formatted(date: .omitted, time: .shortened) } ?? "Open Netlock")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) {
            Color(.systemBackground)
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
        .description("Protection status and today's blocked count.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
