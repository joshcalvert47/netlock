import AVFoundation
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
                    page(.protection) { ParentProtectionView() }
                }
                if opened.contains(.settings) {
                    page(.settings) { ParentSettingsView() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            ParentTabBar(tab: $tab, hasAlerts: hasUnseenAlerts, showsProtection: protectThisPhone)
        }
        .parentThemeBackdrop()
        .onChange(of: tab) { _, value in
            opened.insert(value)
        }
        .onChange(of: protectThisPhone) { _, on in
            if on {
                opened.insert(.protection)
                tab = .protection
            } else if tab == .protection {
                tab = .children
            }
        }
        .sheet(isPresented: $showAdd) {
            if model.token != nil {
                AddChildView()
            }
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
            "Netlock",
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
    @State private var showSignIn = false
    @State private var showCreateAccount = false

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
                title: "Netlock",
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
            .sheet(isPresented: $showSignIn) {
                SignInView()
            }
            .sheet(isPresented: $showCreateAccount) {
                CreateAccountView()
            }
        }
    }

    private var welcomeCard: some View {
        ParentCard {
            HStack(spacing: 12) {
                ParentSymbolTile(symbol: "person.2.fill", tint: ParentTheme.accent)
                Text("Parent account")
                    .font(.system(.body, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
            }

            Text("Sign in or create an account with your email first. Then add a child phone: on the child's phone, open Netlock, go to Settings, then Family link, then Link to a Parent, tap Get Link Code, and type that code here.")
                .font(.footnote)
                .foregroundStyle(ParentTheme.body)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                showCreateAccount = true
            } label: {
                Text("Create Account")
            }
            .buttonStyle(ParentGlassButtonStyle())

            Button {
                showSignIn = true
            } label: {
                Text("Sign In")
            }
            .buttonStyle(ParentGlassButtonStyle(prominent: false))

            Text("The same email and password works on every parent phone and shows every linked child. Another parent can join when you invite their email in Settings. A family saved before accounts existed can make an account in Settings.")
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

        }
    }

    private func summaryTile(symbol: String, title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: ParentTheme.cornerSmall, style: .continuous)
                    .fill(tint.opacity(0.16))
                Image(systemName: symbol)
                    .font(.system(.body, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)

            Text(value)
                .font(.system(.title2, weight: .bold))
                .foregroundStyle(ParentTheme.ink)
                .monospacedDigit()
            Text(title)
                .font(.system(.caption, weight: .semibold))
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
                footer: "Tap a child to see its state and change its settings."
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
                Divider()
                if model.childCount >= model.maxChildren {
                    ParentNoticeCard(
                        symbol: "lock.fill",
                        tint: ParentTheme.orange,
                        title: "Family is full",
                        message: "This family has \(model.childCount) of \(model.maxChildren) children. Redeem an extra-child code in Settings to add more places."
                    )
                } else {
                    Button {
                        showAdd = true
                    } label: {
                        Text("Add a Child")
                    }
                    .buttonStyle(ParentGlassButtonStyle())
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
                        .font(.system(.callout, weight: .bold))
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
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                HStack(spacing: 6) {
                    Text(child.status.stateText)
                        .font(.system(.caption, weight: .bold))
                        .foregroundStyle(tint)
                    Text("·")
                        .foregroundStyle(ParentTheme.body)
                    Text(child.status.lastSeenText)
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(ParentTheme.body)
                }
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.system(.footnote, weight: .bold))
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
                            .font(.system(.subheadline, weight: .bold))
                            .foregroundStyle(ParentTheme.body)
                        TextField("Search child or alert", text: $query)
                            .font(.system(.subheadline, weight: .semibold))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(ParentTheme.track.opacity(0.55), in: RoundedRectangle(cornerRadius: ParentTheme.cornerSmall, style: .continuous))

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
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
                Text(event.title)
                    .font(.system(.caption, weight: .bold))
                    .foregroundStyle(tint)
                Text(event.detail)
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)
                Text(event.timeText)
                    .font(.system(.caption2, weight: .semibold))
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
    @State private var fromChildId: String?
    @State private var showScanner = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ParentSheetHeader(symbol: "person.badge.plus", title: "Add a Child") { dismiss() }

                ParentCardGroup(title: "Code from the child phone") {
                    Text("On the child's phone, open Netlock, go to Settings, then Family link, then Link to a Parent. Type the 8-character code here, or scan the QR code shown under it.")
                        .font(.footnote)
                        .foregroundStyle(ParentTheme.body)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider()

                    TextField("ABCD2345", text: $code)
                        .font(.system(.title, design: .monospaced, weight: .bold))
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

                    Button {
                        showScanner = true
                    } label: {
                        Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                    }
                    .buttonStyle(ParentGlassButtonStyle(prominent: false))
                }

                if !model.children.isEmpty {
                    ParentCardGroup(title: "Move a child to a new phone") {
                        Text("New phone? Keep the same settings, backups and week report. The old phone is removed from the family.")
                            .font(.footnote)
                            .foregroundStyle(ParentTheme.body)
                            .fixedSize(horizontal: false, vertical: true)

                        Divider()

                        copyOption("Nothing", id: nil)
                        ForEach(model.children) { child in
                            Divider()
                            copyOption(child.name, id: child.childId)
                        }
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
                        let ok = await model.claim(
                            code: code,
                            parentName: parentName,
                            fromChildId: fromChildId
                        )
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
        .sheet(isPresented: $showScanner) {
            QRScanSheet { scanned in
                code = scanned
            }
        }
    }

    /// One choice in the copy-settings list: a child name, or "Nothing".
    private func copyOption(_ title: String, id: String?) -> some View {
        Button {
            fromChildId = id
        } label: {
            HStack(spacing: 12) {
                Image(systemName: fromChildId == id ? "checkmark.circle.fill" : "circle")
                    .font(.system(.title3, weight: .semibold))
                    .foregroundStyle(fromChildId == id ? ParentTheme.accent : ParentTheme.body)
                Text(title)
                    .font(.system(.callout, weight: .semibold))
                    .foregroundStyle(ParentTheme.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(fromChildId == id ? .isSelected : [])
    }
}

/// The header every parent sheet wears: Cancel on the left, then the icon tile
/// and the sheet title, so Add a Child, Sign In and Create Account start the same way.
private struct ParentSheetHeader: View {
    let symbol: String
    let title: String
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Button("Cancel", action: onCancel)
                    .font(.system(.callout, weight: .semibold))
                Spacer(minLength: 0)
            }
            HStack(spacing: 12) {
                ParentSymbolTile(symbol: symbol, tint: ParentTheme.accent)
                Text(title)
                    .font(.system(.title2, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
            }
        }
    }
}

// MARK: - Email account

/// A password field in the same shape as CardField. The text is hidden.
struct ParentSecretField: View {
    let symbol: String
    let placeholder: String
    @Binding var text: String
    var contentType: UITextContentType? = nil

    var body: some View {
        HStack(spacing: 12) {
            ParentSymbolTile(symbol: symbol, tint: ParentTheme.accent)
            SecureField(placeholder, text: $text)
                .font(.system(.callout, weight: .semibold))
                .textContentType(contentType)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
    }
}

/// A big centered field for a 6-digit email code.
private struct ParentDigitCodeField: View {
    @Binding var code: String
    var length = 6

    var body: some View {
        TextField(String(repeating: "0", count: length), text: $code)
            .font(.system(.title, design: .monospaced, weight: .bold))
            .foregroundStyle(ParentTheme.ink)
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .multilineTextAlignment(.center)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                ParentTheme.accent.opacity(0.10),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .onChange(of: code) { _, value in
                let digits = value.filter { $0.isNumber }
                let next = String(digits.prefix(length))
                if next != value { code = next }
            }
    }
}

/// The inline error text shared by the account sheets.
private struct ParentAuthMessageCard: View {
    let message: String

    var body: some View {
        ParentCard {
            Text(message)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ParentTheme.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The verify step shared by Create Account, Sign In and Settings.
struct VerifyEmailStep: View {
    @Environment(ParentModel.self) private var model
    let email: String
    let title: String
    let onCancel: () -> Void
    let onDone: () -> Void

    @State private var code = ""
    @State private var isWorking = false
    @State private var isResending = false
    @State private var resent = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ParentSheetHeader(symbol: "envelope.badge.fill", title: title, onCancel: onCancel)

                ParentCardGroup(title: "Email code") {
                    Text("We sent a 6-digit code to \(email). It works for 10 minutes.")
                        .font(.footnote)
                        .foregroundStyle(ParentTheme.body)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider()

                    ParentDigitCodeField(code: $code)

                    if resent {
                        Text("A new code was sent.")
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(ParentTheme.accent)
                    }
                }

                if let message = model.message {
                    ParentAuthMessageCard(message: message)
                }

                Button {
                    Task {
                        isWorking = true
                        let ok = await model.verifyEmail(email: email, code: code)
                        isWorking = false
                        if ok { onDone() }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isWorking {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "checkmark")
                        }
                        Text(isWorking ? "Verifying…" : "Verify Email")
                    }
                }
                .buttonStyle(ParentGlassButtonStyle())
                .disabled(code.count != 6 || isWorking)

                Button {
                    Task {
                        isResending = true
                        resent = await model.resendCode(email: email)
                        isResending = false
                    }
                } label: {
                    Text(isResending ? "Sending…" : "Resend Code")
                }
                .buttonStyle(ParentGlassButtonStyle(prominent: false))
                .disabled(isResending || isWorking)
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .parentThemeBackdrop()
        .presentationDetents([.large])
    }
}

// MARK: - Sign in

struct SignInView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var verifyEmail: String?
    @State private var showForgot = false

    var body: some View {
        Group {
            if let verifyEmail {
                VerifyEmailStep(
                    email: verifyEmail,
                    title: "Verify Email",
                    onCancel: { dismiss() },
                    onDone: { dismiss() }
                )
            } else {
                form
            }
        }
        .sheet(isPresented: $showForgot) {
            ForgotPasswordView()
                .presentationDetents([.large])
        }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ParentSheetHeader(symbol: "person.crop.circle.badge.checkmark", title: "Sign In") { dismiss() }

                ParentCardGroup(
                    title: "Parent account",
                    footer: "Use the same email and password on every parent phone in this family."
                ) {
                    CardField(
                        symbol: "envelope.fill",
                        placeholder: "Email",
                        text: $email,
                        keyboardType: .emailAddress
                    )
                    Divider()
                    ParentSecretField(
                        symbol: "lock.fill",
                        placeholder: "Password",
                        text: $password,
                        contentType: .password
                    )
                }

                if let message = model.message {
                    ParentAuthMessageCard(message: message)
                }

                Button {
                    Task {
                        isWorking = true
                        let outcome = await model.signIn(email: email, password: password)
                        isWorking = false
                        switch outcome {
                        case .ok:
                            dismiss()
                        case .verifyRequired:
                            verifyEmail = ParentModel.cleanEmail(email)
                        case .failed:
                            break
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isWorking {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "arrow.right.circle.fill")
                        }
                        Text(isWorking ? "Signing In…" : "Sign In")
                    }
                }
                .buttonStyle(ParentGlassButtonStyle())
                .disabled(email.isEmpty || password.isEmpty || isWorking)

                Button {
                    showForgot = true
                } label: {
                    Text("Forgot Password?")
                }
                .buttonStyle(ParentGlassButtonStyle(prominent: false))
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .parentThemeBackdrop()
        .presentationDetents([.large])
    }
}

// MARK: - Create account

struct CreateAccountView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var name = FamilyLinkController.deviceName
    @State private var password = ""
    @State private var isWorking = false
    @State private var verifyEmail: String?

    var body: some View {
        if let verifyEmail {
            VerifyEmailStep(
                email: verifyEmail,
                title: "Verify Email",
                onCancel: { dismiss() },
                onDone: { dismiss() }
            )
        } else {
            form
        }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ParentSheetHeader(symbol: "envelope.fill", title: "Create Account") { dismiss() }

                ParentCardGroup(
                    title: "Parent account",
                    footer: "Use at least 8 characters for the password. We email a 6-digit code to check the address. If this phone is already linked to children, the account attaches to this family."
                ) {
                    CardField(
                        symbol: "envelope.fill",
                        placeholder: "Email",
                        text: $email,
                        keyboardType: .emailAddress
                    )
                    Divider()
                    CardField(
                        symbol: "person.fill",
                        placeholder: "Parent name (optional)",
                        text: $name,
                        capitalization: .words,
                        keyboardType: .default
                    )
                    Divider()
                    ParentSecretField(
                        symbol: "lock.fill",
                        placeholder: "Password",
                        text: $password,
                        contentType: .newPassword
                    )
                }

                if let message = model.message {
                    ParentAuthMessageCard(message: message)
                }

                Button {
                    Task {
                        isWorking = true
                        let outcome = await model.signUp(email: email, password: password, name: name)
                        isWorking = false
                        if outcome == .verifyRequired {
                            verifyEmail = ParentModel.cleanEmail(email)
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isWorking {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "person.badge.plus")
                        }
                        Text(isWorking ? "Creating…" : "Create Account")
                    }
                }
                .buttonStyle(ParentGlassButtonStyle())
                .disabled(email.isEmpty || password.count < 8 || isWorking)
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .parentThemeBackdrop()
        .presentationDetents([.large])
    }
}

// MARK: - Forgot password

struct ForgotPasswordView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var code = ""
    @State private var newPassword = ""
    @State private var sent = false
    @State private var isWorking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ParentSheetHeader(symbol: "key.fill", title: "Forgot Password") { dismiss() }

                if !sent {
                    requestStep
                } else {
                    resetStep
                }
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .parentThemeBackdrop()
        .presentationDetents([.large])
    }

    private var requestStep: some View {
        Group {
            ParentCardGroup(title: "Email") {
                Text("Enter the email for your parent account. We will send a 6-digit reset code.")
                    .font(.footnote)
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                CardField(
                    symbol: "envelope.fill",
                    placeholder: "Email",
                    text: $email,
                    keyboardType: .emailAddress
                )
            }

            if let message = model.message {
                ParentAuthMessageCard(message: message)
            }

            Button {
                Task {
                    isWorking = true
                    let ok = await model.requestPasswordReset(email: email)
                    isWorking = false
                    if ok { sent = true }
                }
            } label: {
                HStack(spacing: 8) {
                    if isWorking {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "paperplane.fill")
                    }
                    Text(isWorking ? "Sending…" : "Send Reset Code")
                }
            }
            .buttonStyle(ParentGlassButtonStyle())
            .disabled(!email.contains("@") || isWorking)
        }
    }

    private var resetStep: some View {
        Group {
            ParentCardGroup(title: "Reset code") {
                Text("If an account exists for \(ParentModel.cleanEmail(email)), we sent a 6-digit code. It works for 10 minutes.")
                    .font(.footnote)
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                ParentDigitCodeField(code: $code)
            }

            ParentCardGroup(
                title: "New password",
                footer: "Use at least 8 characters. Resetting the password signs out every other parent phone in this family."
            ) {
                ParentSecretField(
                    symbol: "lock.fill",
                    placeholder: "New password",
                    text: $newPassword,
                    contentType: .newPassword
                )
            }

            if let message = model.message {
                ParentAuthMessageCard(message: message)
            }

            Button {
                Task {
                    isWorking = true
                    let ok = await model.resetPassword(email: email, code: code, newPassword: newPassword)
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
                    Text(isWorking ? "Resetting…" : "Reset Password")
                }
            }
            .buttonStyle(ParentGlassButtonStyle())
            .disabled(code.count != 6 || newPassword.count < 8 || isWorking)

            Button {
                Task {
                    isWorking = true
                    _ = await model.requestPasswordReset(email: email)
                    isWorking = false
                }
            } label: {
                Text("Send a New Code")
            }
            .buttonStyle(ParentGlassButtonStyle(prominent: false))
            .disabled(isWorking)
        }
    }
}

// MARK: - QR scanner

/// A sheet that scans a Netlock link QR code with the camera. It reads only
/// codes that start with `netlock-pair:` and hands the 8-character code back.
struct QRScanSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onCode: (String) -> Void

    private enum Status: Equatable {
        case checking
        case scanning
        case denied
        case unavailable
    }

    @State private var status: Status = .checking
    @State private var handled = false

    var body: some View {
        NavigationStack {
            Group {
                switch status {
                case .checking:
                    ProgressView("Opening camera…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .denied:
                    messageView(
                        symbol: "camera.fill",
                        title: "Camera is off",
                        text: "Netlock needs the camera to scan the QR code on the child phone. Turn on camera access for Netlock in Settings, or type the 8-character code instead."
                    ) {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            Button("Open Settings") {
                                UIApplication.shared.open(url)
                            }
                            .buttonStyle(ParentGlassButtonStyle())
                        }
                    }
                case .unavailable:
                    messageView(
                        symbol: "camera.fill",
                        title: "Camera not available",
                        text: "This device cannot use the camera here. Type the 8-character code instead."
                    ) { EmptyView() }
                case .scanning:
                    ZStack {
                        QRScannerView { text in
                            handle(text)
                        }
                        .ignoresSafeArea()

                        VStack {
                            Spacer(minLength: 0)
                            Text("Point the camera at the QR code on the child phone.")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .padding(12)
                                .background(
                                    Color.black.opacity(0.6),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                                .padding(20)
                        }
                    }
                }
            }
            .navigationTitle("Scan QR Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task { checkAccess() }
        }
    }

    @ViewBuilder
    private func messageView<Actions: View>(
        symbol: String,
        title: String,
        text: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        VStack(spacing: 16) {
            ParentSymbolTile(symbol: symbol, tint: ParentTheme.accent)
            Text(title)
                .font(.system(.title3, weight: .bold))
                .foregroundStyle(ParentTheme.ink)
            Text(text)
                .font(.footnote)
                .foregroundStyle(ParentTheme.body)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            actions()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func checkAccess() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            status = AVCaptureDevice.default(for: .video) == nil ? .unavailable : .scanning
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                Task { @MainActor in
                    if !granted {
                        status = .denied
                    } else {
                        status = AVCaptureDevice.default(for: .video) == nil ? .unavailable : .scanning
                    }
                }
            }
        default:
            status = .denied
        }
    }

    private func handle(_ text: String) {
        guard !handled, let code = QRCode.pairCode(from: text) else { return }
        handled = true
        onCode(code)
        dismiss()
    }
}

/// The camera preview and QR detection for `QRScanSheet`.
struct QRScannerView: UIViewControllerRepresentable {
    let onText: (String) -> Void

    func makeUIViewController(context: Context) -> QRScannerController {
        let controller = QRScannerController()
        controller.onText = onText
        return controller
    }

    func updateUIViewController(_ controller: QRScannerController, context: Context) {
        controller.onText = onText
    }
}

final class QRScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onText: ((String) -> Void)?

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.joshc.Netlock.qr")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var configured = false
    private var lastText = ""
    private var lastSent = Date.distantPast

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configure()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        queue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    private func configure() {
        guard !configured,
              let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else { return }
        session.beginConfiguration()
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        if output.availableMetadataObjectTypes.contains(.qr) {
            output.metadataObjectTypes = [.qr]
        }
        session.commitConfiguration()
        configured = true

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer
    }

    private func start() {
        guard configured else { return }
        queue.async { [session] in
            if !session.isRunning { session.startRunning() }
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              object.type == .qr,
              let text = object.stringValue,
              QRCode.pairCode(from: text) != nil
        else { return }
        let now = Date()
        if text == lastText, now.timeIntervalSince(lastSent) < 2 { return }
        lastText = text
        lastSent = now
        onText?(text)
    }
}
