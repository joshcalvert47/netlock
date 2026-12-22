import SwiftUI

/// A separate screen for choosing which apps on the child phone are blocked.
/// It uses a native List so a long app list scrolls smoothly.
struct BlockedAppsView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let childId: String
    @Binding var draft: ChildSettings
    var onSet: (ChildSettings) -> Void

    @State private var query = ""
    @StateObject private var appMeta = AppMetadataStore.shared

    private var child: ChildRecord? { model.child(childId) }

    private var apps: [InstalledApp] { child?.installedAppList ?? [] }

    private var filtered: [InstalledApp] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return apps }
        return apps.filter {
            $0.name.localizedCaseInsensitiveContains(text)
                || $0.id.localizedCaseInsensitiveContains(text)
        }
    }

    private var blockedCount: Int { draft.blockedApps.count }

    var body: some View {
        VStack(spacing: 0) {
            header

            if apps.isEmpty {
                emptyState
            } else {
                if apps.count > 8 {
                    searchField
                }
                list
            }
        }
        .parentThemeBackdrop()
        .toolbar(.hidden, for: .navigationBar)
        .parentSwipeToGoBack()
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(.callout, weight: .bold))
                    .foregroundStyle(ParentTheme.accent)
                    .frame(width: 44, height: 44)
                    .parentGlassControl(cornerRadius: 22)
            }
            .buttonStyle(ParentPressableStyle())
            .accessibilityLabel("Back")

            ZStack {
                RoundedRectangle(cornerRadius: ParentTheme.cornerSmall, style: .continuous)
                    .fill(ParentTheme.accent.opacity(0.16))
                Image(systemName: "app.badge.fill")
                    .font(.system(.title3, weight: .semibold))
                    .foregroundStyle(ParentTheme.accent)
            }
            .frame(width: 46, height: 46)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Blocked apps")
                    .font(.system(.title2, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(blockedCount == 0 ? "None selected" : "\(blockedCount) selected")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(ParentTheme.body)
            TextField("Search apps", text: $query)
                .font(.system(.subheadline, weight: .semibold))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            ParentTheme.track.opacity(0.6),
            in: RoundedRectangle(cornerRadius: ParentTheme.cornerSmall, style: .continuous)
        )
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    // MARK: - List

    private var list: some View {
        let items = filtered
        return List {
            Section {
                if items.isEmpty {
                    Text("No apps match “\(query)”.")
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(ParentTheme.body)
                        .listRowBackground(ParentTheme.card)
                } else {
                    ForEach(items) { app in
                        appRow(app)
                    }
                }
            } footer: {
                Text("Chosen apps are locked on the child phone by Screen Time until you turn them off here. Turning on any app turns on Block apps on both phones. Changes apply when the child phone next syncs.")
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 44)
    }

    private func appRow(_ app: InstalledApp) -> some View {
        let isBlocked = draft.blockedApps.contains(app.id)
        let name = appMeta.displayName(id: app.id, reported: app.name)
        return HStack(spacing: 12) {
            AppIconView(id: app.id, tint: isBlocked ? ParentTheme.red : .secondary)
            Text(name)
                .font(.system(.callout, weight: .semibold))
                .foregroundStyle(ParentTheme.ink)
                .lineLimit(1)
            Spacer(minLength: 8)
            Toggle("Block \(name)", isOn: Binding(
                get: { draft.blockedApps.contains(app.id) },
                set: { value in setBlocked(app, value) }
            ))
            .labelsHidden()
            .tint(ParentTheme.red)
        }
        .listRowBackground(ParentTheme.card)
        .listRowSeparatorTint(ParentTheme.hairline)
    }

    private var emptyState: some View {
        ScrollView {
            ParentCard {
                Text("The child phone has not sent its app list yet. It sends the list when it next syncs with the parent app.")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private func setBlocked(_ app: InstalledApp, _ blocked: Bool) {
        var updated = draft
        updated.blockedApps.removeAll { $0 == app.id }
        if blocked {
            updated.blockedApps.append(app.id)
        }
        onSet(updated)
    }
}
