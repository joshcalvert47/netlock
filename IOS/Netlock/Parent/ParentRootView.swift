import SwiftUI
import UIKit

struct ParentRootView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("protectThisPhone") private var protectThisPhone = false

    @State private var tab: ParentTab = .children
    @State private var opened: Set<ParentTab> = [.children]
    @State private var showAdd = false
    @State private var childrenPath = NavigationPath()
    @State private var reviewTarget: ParentReviewTarget?

    private var hasUnseenAlerts: Bool {
        model.children.contains { model.hasUnseenEvents($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if opened.contains(.alerts) {
                    page(.alerts) { ParentAlertsPage(reviewTarget: $reviewTarget) }
                }
                if opened.contains(.children) {
                    page(.children) { ParentChildrenPage(showAdd: $showAdd, path: $childrenPath) }
                }
                if protectThisPhone, opened.contains(.protection) {
                    page(.protection) {
                        VStack(spacing: 0) {
                            HStack {
                                Button {
                                    tab = .children
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "chevron.left")
                                        Text("Parent")
                                    }
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(ParentTheme.accent)
                                    .padding(.vertical, 8)
                                    .padding(.trailing, 12)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                            .background(ParentTheme.card)
                            Divider()
                            RootView()
                        }
                    }
                }
                if opened.contains(.settings) {
                    page(.settings) { ParentSettingsView() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !(protectThisPhone && tab == .protection) {
                ParentTabBar(tab: $tab, hasAlerts: hasUnseenAlerts, showsProtection: protectThisPhone)
            }
        }
        .parentThemeBackdrop()
        .onChange(of: tab) { _, value in
            opened.insert(value)
        }
        .onChange(of: protectThisPhone) { _, on in
            if !on && tab == .protection {
                tab = .children
            }
        }
        .sheet(isPresented: $showAdd) {
            AddChildView()
        }
        .fullScreenCover(item: $reviewTarget) { target in
            switch target {
            case .site(let childId, let requestId):
                RequestReviewView(childId: childId, requestId: requestId)
            case .change(let childId, let eventId):
                ChangeRequestReviewView(childId: childId, eventId: eventId)
            }
        }
        .task {
            await model.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(120))
                await model.refresh(silent: true)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                ParentNotifier.requestAuthorization()
                consumeRoute()
                Task { await model.refresh(silent: !model.children.isEmpty) }
            } else if phase == .background {
                ParentBackgroundRefresh.schedule()
            }
        }
        .task { consumeRoute() }
        .onAppear { consumeRoute() }
        .onReceive(NotificationCenter.default.publisher(for: .parentOpenChild)) { _ in
            consumeRoute()
        }
        .onReceive(NotificationCenter.default.publisher(for: .parentPushReceived)) { _ in
            Task { await model.refresh(silent: true) }
        }
        .alert(
            "Netlock Parent",
            isPresented: Binding(
                get: { model.message != nil && !showAdd },
                set: { if !$0 { model.message = nil } }
            )
        ) {
            Button("OK", role: .cancel) { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
    }

    /// Opens the child settings page when a notification or a request row asks
    /// for it.
    private func consumeRoute() {
        if let eventId = ParentRoute.pendingAcceptEventId {
            model.acceptRequest(eventId)
            ParentRoute.pendingAcceptEventId = nil
        }
        guard let childId = ParentRoute.pendingChildId else { return }
        ParentRoute.pendingChildId = nil
        opened.insert(.children)
        tab = .children
        // A site request notification opens the allow or deny screen at once.
        if let requestId = ParentRoute.pendingRequestId {
            ParentRoute.pendingRequestId = nil
            childrenPath = NavigationPath()
            routeTap(childId: childId, eventId: requestId)
            return
        }
        childrenPath = NavigationPath([childId])
    }

    /// Waits for the child list if it is still loading, then opens the request
    /// screen when the event is an open site request. Other events open the
    /// child page as before.
    private func routeTap(childId: String, eventId: String) {
        Task { @MainActor in
            // Always pull fresh data first. The cached child list may not hold
            // the new request or event yet, and then the review screen would
            // be skipped in favour of the plain child page.
            await model.refresh(silent: true)
            var tries = 0
            while model.child(childId) == nil && tries < 25 {
                try? await Task.sleep(for: .milliseconds(200))
                tries += 1
            }
            let child = model.child(childId)
            let isOpenRequest = child?.requestList.contains { $0.id == eventId && $0.isOpen } ?? false
            let isChangeRequest = child?.eventList.contains { $0.id == eventId && $0.kind == "request" } ?? false
            if isOpenRequest {
                reviewTarget = .site(childId: childId, requestId: eventId)
            } else if isChangeRequest {
                reviewTarget = .change(childId: childId, eventId: eventId)
            } else {
                childrenPath = NavigationPath([childId])
            }
        }
    }

    private func page<Content: View>(
        _ item: ParentTab,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isCurrent = tab == item

        return content()
            .opacity(isCurrent ? 1 : 0)
            .allowsHitTesting(isCurrent)
            .accessibilityHidden(!isCurrent)
    }
}

// MARK: - Children

struct ParentChildrenPage: View {
    @Environment(ParentModel.self) private var model
    @Binding var showAdd: Bool
    @Binding var path: NavigationPath
    @State private var showJoin = false

    private var subtitle: String {
        if model.token == nil { return "No parent link yet" }
        let count = model.children.count
        if count == 0 { return "No children linked" }
        return count == 1 ? "1 child linked" : "\(count) children linked"
    }

    private var hasUnseenAlerts: Bool {
        model.children.contains { model.hasUnseenEvents($0) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ParentScreenScaffold(
                symbol: "person.2.fill",
                title: "Netlock Parent",
                subtitle: subtitle,
                isRefreshing: model.isRefreshing,
                onRefresh: { Task { await model.refresh() } }
            ) {
                if model.token == nil {
                    welcomeCard
                } else {
                    summaryCard
                    childrenGroup
                }
            }
            .refreshable { await model.refresh() }
            .navigationDestination(for: String.self) { childId in
                ChildDetailView(childId: childId)
            }
            .sheet(isPresented: $showJoin) {
                JoinFamilyView()
            }
        }
    }

    private var welcomeCard: some View {
        ParentCard {
            HStack(spacing: 12) {
                ParentSymbolTile(symbol: "person.2.fill", tint: ParentTheme.accent)
                Text("Link a child phone")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
            }

            Text("On the child's phone, open Netlock, go to Settings, then Family link, then Link to a Parent. Tap Get Link Code. Type that code here.")
                .font(.footnote)
                .foregroundStyle(ParentTheme.body)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                showAdd = true
            } label: {
                Text("Add a Child")
            }
            .buttonStyle(ParentGlassButtonStyle())

            Button {
                showJoin = true
            } label: {
                Text("Join a Family")
            }
            .buttonStyle(ParentGlassButtonStyle(prominent: false))

            Text("Join a family when another parent phone already linked the children. That phone shows an 8-character invite code under Settings.")
                .font(.footnote)
                .foregroundStyle(ParentTheme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var summaryCard: some View {
        let healthy = model.children.filter { $0.status.isHealthy }.count
        let alerts = model.alerts.count
        return ParentCard {
            HStack(alignment: .center) {
                ParentStatusBadge(
                    text: model.children.isEmpty ? "No children" : "Family link on",
                    tint: model.children.isEmpty ? ParentTheme.orange : ParentTheme.accent
                )
                Spacer(minLength: 0)
                if hasUnseenAlerts {
                    ParentStatusBadge(text: "New alerts", tint: ParentTheme.red)
                }
            }

            if model.isOffline {
                ParentStatusBadge(text: "Offline — showing last data", tint: ParentTheme.orange)
            }

            HStack(spacing: 14) {
                summaryTile(
                    symbol: "iphone",
                    title: "Children",
                    value: "\(model.children.count)",
                    tint: ParentTheme.accent
                )
                summaryTile(
                    symbol: "checkmark.shield.fill",
                    title: "Protected",
                    value: "\(healthy)",
                    tint: healthy == model.children.count && !model.children.isEmpty ? ParentTheme.accent : ParentTheme.orange
                )
                summaryTile(
                    symbol: "bell.fill",
                    title: "Alerts",
                    value: "\(alerts)",
                    tint: alerts > 0 ? ParentTheme.orange : ParentTheme.body
                )
            }

            Button {
                showAdd = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                    Text("Add a Child")
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(ParentGlassButtonStyle(prominent: false))
        }
    }

    private func summaryTile(symbol: String, title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(0.16))
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)

            Text(value)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(ParentTheme.ink)
                .monospacedDigit()
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ParentTheme.body)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ParentTheme.track.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var childrenGroup: some View {
        if model.children.isEmpty {
            ParentCardGroup(title: "Children") {
                ParentNoticeCard(
                    symbol: "plus.circle",
                    tint: ParentTheme.accent,
                    title: "No children yet",
                    message: "Tap Add a Child and type the 8-character code from the child phone."
                )
                Button {
                    showAdd = true
                } label: {
                    Text("Add a Child")
                }
                .buttonStyle(ParentGlassButtonStyle())
            }
        } else {
            ParentCardGroup(
                title: "Children",
                footer: "Tap a child to see its state and change its settings. Children check for changes every few seconds while the app is open."
            ) {
                ForEach(model.children) { child in
                    NavigationLink(value: child.childId) {
                        ChildRow(child: child, hasAlert: model.hasUnseenEvents(child))
                    }
                    .buttonStyle(ParentPressableStyle())
                    .tint(.primary)

                    if child.id != model.children.last?.id {
                        Divider()
                    }
                }
            }
        }
    }
}

private struct ChildRow: View {
    let child: ChildRecord
    var hasAlert = false

    private var tint: Color {
        if child.status.revoked == true { return .red }
        if child.status.paused == true { return .orange }
        return child.status.isHealthy ? ParentTheme.accent : .secondary
    }

    var body: some View {
        HStack(spacing: 12) {
            ParentSymbolTile(symbol: "iphone", tint: tint)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(child.name)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)
                        .lineLimit(1)
                    if hasAlert {
                        Circle()
                            .fill(ParentTheme.red)
                            .frame(width: 8, height: 8)
                            .accessibilityLabel("New alert")
                    }
                }
                Text(child.deviceText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                HStack(spacing: 6) {
                    Text(child.status.stateText)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(tint)
                    Text("·")
                        .foregroundStyle(ParentTheme.body)
                    Text(child.status.lastSeenText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ParentTheme.body)
                }
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(ParentTheme.body.opacity(0.6))
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }
}

// MARK: - Alerts

private enum AlertFilter: String, CaseIterable, Identifiable {
    case all
    case requests
    case tamper
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All"
        case .requests: return "Requests"
        case .tamper: return "Tamper"
        case .other: return "Other"
        }
    }
}

struct ParentAlertsPage: View {
    @Environment(ParentModel.self) private var model
    @Binding var reviewTarget: ParentReviewTarget?

    @State private var filter: AlertFilter = .all
    @State private var query = ""

    private var alerts: [ChildAlert] { model.alerts }

    private var filteredAlerts: [ChildAlert] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return alerts.filter { item in
            let matchesFilter: Bool
            switch filter {
            case .all:
                matchesFilter = true
            case .requests:
                matchesFilter = item.event.kind == "request"
            case .tamper:
                matchesFilter = item.event.kind == "tamper"
            case .other:
                matchesFilter = item.event.kind != "request" && item.event.kind != "tamper"
            }
            guard matchesFilter else { return false }
            guard !search.isEmpty else { return true }
            return item.child.name.localizedCaseInsensitiveContains(search)
                || item.event.detail.localizedCaseInsensitiveContains(search)
                || item.event.title.localizedCaseInsensitiveContains(search)
        }
    }

    private var subtitle: String {
        let count = alerts.count
        if count == 0 { return "Nothing to report" }
        return count == 1 ? "1 event" : "\(count) events"
    }

    var body: some View {
        NavigationStack {
            ParentScreenScaffold(
                symbol: "bell.fill",
                title: "Alerts",
                subtitle: subtitle,
                tint: alerts.isEmpty ? ParentTheme.accent : ParentTheme.orange,
                isRefreshing: model.isRefreshing,
                onRefresh: { Task { await model.refresh() } }
            ) {
                ParentCard {
                    Picker("Show", selection: $filter) {
                        ForEach(AlertFilter.allCases) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(ParentTheme.body)
                        TextField("Search child or alert", text: $query)
                            .font(.system(size: 15, weight: .semibold))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(ParentTheme.track.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Button {
                        model.markAllViewed()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle")
                            Text("Mark all read")
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(ParentGlassButtonStyle(prominent: false))
                }

                if filteredAlerts.isEmpty {
                    ParentCard {
                        ParentNoticeCard(
                            symbol: "checkmark.shield.fill",
                            tint: ParentTheme.accent,
                            title: alerts.isEmpty ? "No child activity yet" : "No alerts match",
                            message: alerts.isEmpty
                                ? "This phone notifies you when a child phone changes a setting, enters a wrong PIN, or loses protection."
                                : "Try another filter or search word."
                        )
                    }
                } else {
                    ParentCardGroup(
                        title: "Child activity",
                        footer: "Newest first. A notification is sent when a new event arrives. Tap a row to open it."
                    ) {
                        let items = Array(filteredAlerts.prefix(40))
                        ForEach(items) { item in
                            let siteRequest = item.child.requestList.first { $0.id == item.event.id }
                            if item.event.kind == "request", siteRequest != nil {
                                Button {
                                    model.acceptRequest(item.event.id)
                                    reviewTarget = .site(childId: item.child.childId, requestId: item.event.id)
                                } label: {
                                    AlertRow(
                                        child: item.child,
                                        event: item.event,
                                        accepted: model.isAccepted(item.event.id),
                                        siteRequest: true
                                    )
                                }
                                .buttonStyle(ParentPressableStyle())
                                .tint(.primary)
                            } else if item.event.kind == "request" {
                                Button {
                                    reviewTarget = .change(childId: item.child.childId, eventId: item.event.id)
                                } label: {
                                    AlertRow(
                                        child: item.child,
                                        event: item.event,
                                        accepted: false,
                                        siteRequest: false
                                    )
                                }
                                .buttonStyle(ParentPressableStyle())
                                .tint(.primary)
                            } else {
                                NavigationLink {
                                    ChildDetailView(childId: item.child.childId)
                                } label: {
                                    AlertRow(
                                        child: item.child,
                                        event: item.event,
                                        accepted: false,
                                        siteRequest: false
                                    )
                                }
                                .buttonStyle(ParentPressableStyle())
                                .tint(.primary)
                            }

                            if item.id != items.last?.id {
                                Divider()
                            }
                        }
                    }
                }
            }
            .refreshable { await model.refresh() }
        }
    }
}

private struct AlertRow: View {
    let child: ChildRecord
    let event: ChildEvent
    var accepted: Bool = false
    var siteRequest: Bool = false

    private var tint: Color {
        switch event.kind {
        case "tamper": return ParentTheme.red
        case "pin": return ParentTheme.orange
        case "request", "unlink": return ParentTheme.orange
        default: return ParentTheme.accent
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ParentSymbolTile(symbol: event.symbol, tint: tint)

            VStack(alignment: .leading, spacing: 3) {
                Text(child.name)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
                Text(event.title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(tint)
                Text(event.detail)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)
                Text(event.timeText)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
            }

            Spacer(minLength: 8)

            if event.kind == "request" {
                if siteRequest {
                    if accepted {
                        ParentStatusBadge(text: "Reviewed", tint: ParentTheme.accent)
                    } else {
                        ParentStatusBadge(text: "Review", tint: ParentTheme.orange)
                    }
                } else if event.decision == "allowed" {
                    ParentStatusBadge(text: "Accepted", tint: ParentTheme.accent)
                } else if event.decision == "denied" {
                    ParentStatusBadge(text: "Declined", tint: ParentTheme.red)
                } else {
                    ParentStatusBadge(text: "Review", tint: ParentTheme.orange)
                }
            } else if event.kind == "unlink" {
                ParentStatusBadge(text: "Review", tint: ParentTheme.orange)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

// MARK: - Add a child

struct AddChildView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var code = ""
    @State private var parentName = FamilyLinkController.deviceName
    @State private var isWorking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Button("Cancel") { dismiss() }
                        .font(.system(size: 16, weight: .semibold))
                    Spacer(minLength: 0)
                }

                HStack(spacing: 12) {
                    ParentSymbolTile(symbol: "person.badge.plus", tint: ParentTheme.accent)
                    Text("Add a Child")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)
                }

                ParentCardGroup(title: "Code from the child phone") {
                    Text("On the child's phone, open Netlock, go to Settings, then Family link, then Link to a Parent. Type the 8-character code here.")
                        .font(.footnote)
                        .foregroundStyle(ParentTheme.body)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider()

                    TextField("ABCD2345", text: $code)
                        .font(.system(size: 28, weight: .bold, design: .monospaced))
                        .foregroundStyle(ParentTheme.ink)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(
                            ParentTheme.accent.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .onChange(of: code) { _, value in
                            let cleaned = value.uppercased().filter { $0.isLetter || $0.isNumber }
                            code = String(cleaned.prefix(8))
                        }
                }

                ParentCardGroup(title: "This parent phone") {
                    CardField(
                        symbol: "iphone",
                        placeholder: "Parent name",
                        text: $parentName,
                        capitalization: .words,
                        keyboardType: .default
                    )
                }

                if let message = model.message {
                    ParentCard {
                        Text(message)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(ParentTheme.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Button {
                    Task {
                        isWorking = true
                        let ok = await model.claim(code: code, parentName: parentName)
                        isWorking = false
                        if ok { dismiss() }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isWorking {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "checkmark")
                        }
                        Text(isWorking ? "Adding…" : "Add Child")
                    }
                }
                .buttonStyle(ParentGlassButtonStyle())
                .disabled(code.count != 8 || isWorking)
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .parentThemeBackdrop()
        .presentationDetents([.large])
    }
}


// MARK: - Join a family

struct JoinFamilyView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var code = ""
    @State private var parentName = FamilyLinkController.deviceName
    @State private var isWorking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Button("Cancel") { dismiss() }
                        .font(.system(size: 16, weight: .semibold))
                    Spacer(minLength: 0)
                }

                HStack(spacing: 12) {
                    ParentSymbolTile(symbol: "person.2.badge.gearshape", tint: ParentTheme.accent)
                    Text("Join a Family")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)
                }

                ParentCardGroup(title: "Invite code from the other parent phone") {
                    Text("On the parent phone that is already linked, open Settings, tap Add Another Parent, and type the 8-character code here.")
                        .font(.footnote)
                        .foregroundStyle(ParentTheme.body)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider()

                    TextField("ABCD2345", text: $code)
                        .font(.system(size: 28, weight: .bold, design: .monospaced))
                        .foregroundStyle(ParentTheme.ink)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(
                            ParentTheme.accent.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .onChange(of: code) { _, value in
                            let cleaned = value.uppercased().filter { $0.isLetter || $0.isNumber }
                            code = String(cleaned.prefix(8))
                        }
                }

                ParentCardGroup(title: "This parent phone") {
                    CardField(
                        symbol: "iphone",
                        placeholder: "Parent name",
                        text: $parentName,
                        capitalization: .words,
                        keyboardType: .default
                    )
                }

                if let message = model.message {
                    ParentCard {
                        Text(message)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(ParentTheme.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Button {
                    Task {
                        isWorking = true
                        let ok = await model.join(code: code, parentName: parentName)
                        isWorking = false
                        if ok { dismiss() }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isWorking {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "checkmark")
                        }
                        Text(isWorking ? "Joining…" : "Join Family")
                    }
                }
                .buttonStyle(ParentGlassButtonStyle())
                .disabled(code.count != 8 || isWorking)
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .parentThemeBackdrop()
        .presentationDetents([.large])
    }
}
