import SwiftUI

enum AllowDuration: String, CaseIterable, Identifiable {
    case thirtyMinutes
    case oneHour
    case oneDay
    case oneWeek
    case always

    var id: String { rawValue }

    var label: String {
        switch self {
        case .thirtyMinutes: "30 minutes"
        case .oneHour: "1 hour"
        case .oneDay: "1 day"
        case .oneWeek: "1 week"
        case .always: "Always"
        }
    }

    var seconds: TimeInterval? {
        switch self {
        case .thirtyMinutes: 30 * 60
        case .oneHour: 60 * 60
        case .oneDay: 24 * 60 * 60
        case .oneWeek: 7 * 24 * 60 * 60
        case .always: nil
        }
    }
}

struct ChildDetailView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let childId: String

    @State private var draft = ChildSettings.defaults
    @State private var didLoad = false
    @State private var pendingSaves = 0
    @State private var newSite = ""
    @State private var newAllow = ""
    @State private var allowDuration: AllowDuration = .oneDay
    @State private var nameDraft = ""
    @State private var showUnlink = false

    private var child: ChildRecord? { model.child(childId) }

    private var isSaving: Bool { pendingSaves > 0 }

    var body: some View {
        Group {
            if let child {
                form(child)
            } else {
                ContentUnavailableView(
                    "Child not found",
                    systemImage: "iphone.slash",
                    description: Text("This child is no longer linked to this parent phone.")
                )
            }
        }
        .navigationTitle(child?.name ?? "Child")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isSaving {
                    ProgressView()
                        .controlSize(.small)
                }
            }
        }
        .task {
            if let child, !didLoad {
                draft = child.settings
                nameDraft = child.name
                didLoad = true
            }
            await model.refresh()
        }
        .onChange(of: child?.settings) { _, newValue in
            guard pendingSaves == 0, let newValue, newValue != draft else { return }
            draft = newValue
        }
        .onChange(of: child?.name) { _, newValue in
            if let newValue, newValue != nameDraft {
                nameDraft = newValue
            }
        }
    }

    // MARK: - Form

    @ViewBuilder
    private func form(_ child: ChildRecord) -> some View {
        Form {
            statusSection(child)
            protectionSection
            quietHoursSection
            blockedSitesSection
            allowedSitesSection
            deviceSection(child)

            if let message = model.message {
                Section {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
        .refreshable { await model.refresh() }
        .confirmationDialog(
            "Unlink \(child.name)?",
            isPresented: $showUnlink,
            titleVisibility: .visible
        ) {
            Button("Unlink", role: .destructive) {
                Task {
                    if await model.unlink(childId: childId) {
                        dismiss()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The child phone stops syncing with this parent phone. Its filter keeps working with the settings already applied.")
        }
    }

    private func statusSection(_ child: ChildRecord) -> some View {
        let status = child.status
        let tint: Color = status.revoked == true
            ? .red
            : (status.paused == true ? .orange : (status.isHealthy ? .green : .secondary))
        return Section("Status") {
            LabeledContent("State") {
                Text(status.stateText)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tint)
            }
            LabeledContent("Last seen", value: status.lastSeenText)
            LabeledContent("Blocked today", value: "\(status.blocked ?? 0)")
            LabeledContent("Lookups today", value: "\(status.queries ?? 0)")
            LabeledContent("Leak check", value: status.canaryText)
            LabeledContent("Parent PIN", value: status.pinSet == true ? "Set" : "Not set")
            if let version = status.appVersion, !version.isEmpty {
                LabeledContent("App version", value: version)
            }
            if let linkedAt = child.linkedAt {
                LabeledContent("Linked", value: dateText(linkedAt))
            }
        }
    }

    private var protectionSection: some View {
        Section {
            Toggle("Adult content filter", isOn: Binding(
                get: { draft.adultFilter },
                set: { value in set { $0.adultFilter = value } }
            ))
            Toggle("Safari skin filter", isOn: Binding(
                get: { draft.skinMask },
                set: { value in set { $0.skinMask = value } }
            ))
            Toggle("Pause Screen Time restrictions", isOn: Binding(
                get: { draft.paused },
                set: { value in set { $0.paused = value } }
            ))
        } header: {
            Text("Protection")
        } footer: {
            Text("The adult filter and the skin filter apply on the child phone. Pausing restrictions lifts app limits, bedtime and the schedule until you turn this off again.")
        }
    }

    private var quietHoursSection: some View {
        Section {
            Toggle("Quiet hours", isOn: Binding(
                get: { draft.quietOn },
                set: { value in set { $0.quietOn = value } }
            ))
            if draft.quietOn {
                DatePicker("Starts", selection: minuteBinding(\.quietStart), displayedComponents: .hourAndMinute)
                DatePicker("Ends", selection: minuteBinding(\.quietEnd), displayedComponents: .hourAndMinute)
            }
        } header: {
            Text("Quiet hours")
        } footer: {
            Text("During quiet hours every app except Netlock, Phone, FaceTime and Messages is shielded on the child phone.")
        }
    }

    private var blockedSitesSection: some View {
        Section {
            ForEach(draft.sites, id: \.self) { site in
                Text(site)
            }
            .onDelete { offsets in
                set { $0.sites.remove(atOffsets: offsets) }
            }

            HStack {
                TextField("example.com", text: $newSite)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button("Add") { addSite() }
                    .disabled(newSite.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        } header: {
            Text("Blocked sites")
        } footer: {
            Text("Up to 50 sites. These are blocked in every app by the filter VPN and in Safari. Swipe a site to remove it.")
        }
    }

    private var allowedSitesSection: some View {
        Section {
            ForEach(draft.allow) { site in
                VStack(alignment: .leading, spacing: 2) {
                    Text(site.domain)
                    Text(site.expiryText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .onDelete { offsets in
                set { $0.allow.remove(atOffsets: offsets) }
            }

            TextField("example.com", text: $newAllow)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Picker("Allow for", selection: $allowDuration) {
                ForEach(AllowDuration.allCases) { duration in
                    Text(duration.label).tag(duration)
                }
            }
            Button("Allow Site") { addAllow() }
                .disabled(newAllow.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: {
            Text("Allowed sites")
        } footer: {
            Text("An allowed site wins over the blocklist and the keyword list on the child phone. A timed site stops working when its time runs out.")
        }
    }

    private func deviceSection(_ child: ChildRecord) -> some View {
        Section {
            TextField("Name", text: $nameDraft)
                .textInputAutocapitalization(.words)
            Button("Save Name") {
                Task { _ = await model.rename(childId: childId, name: nameDraft) }
            }
            .disabled(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || nameDraft == child.name)

            Button("Unlink This Child", role: .destructive) {
                showUnlink = true
            }
        } header: {
            Text("This child")
        } footer: {
            Text("Unlinking removes the child from this parent phone and stops sync. The child phone keeps filtering.")
        }
    }

    // MARK: - Saving

    private func set(_ change: (inout ChildSettings) -> Void) {
        var updated = draft
        change(&updated)
        guard updated != draft else { return }
        draft = updated
        pendingSaves += 1
        Task {
            let saved = await model.updateSettings(childId: childId, settings: updated)
            pendingSaves -= 1
            if pendingSaves == 0, let saved {
                draft = saved
            }
        }
    }

    private func addSite() {
        guard let domain = Self.normaliseDomain(newSite) else {
            model.message = "Enter a site name like example.com."
            return
        }
        guard !draft.sites.contains(domain) else {
            model.message = "That site is already on the blocked list."
            return
        }
        guard draft.sites.count < 50 else {
            model.message = "You can block up to 50 sites."
            return
        }
        newSite = ""
        set { $0.sites.append(domain) }
    }

    private func addAllow() {
        guard let domain = Self.normaliseDomain(newAllow) else {
            model.message = "Enter a site name like example.com."
            return
        }
        let until = allowDuration.seconds.map { (Date().timeIntervalSince1970 + $0) * 1000 }
        guard draft.allow.count < 50 || draft.allow.contains(where: { $0.domain == domain }) else {
            model.message = "You can allow up to 50 sites."
            return
        }
        newAllow = ""
        set { settings in
            settings.allow.removeAll { $0.domain == domain }
            settings.allow.append(AllowedSite(domain: domain, until: until))
        }
    }

    // MARK: - Helpers

    private static func normaliseDomain(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://"] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
        }
        if let slash = name.firstIndex(of: "/") { name = String(name[..<slash]) }
        if name.hasSuffix(".") { name.removeLast() }
        guard name.contains("."), !name.contains(" "), name.count <= 253 else { return nil }
        guard name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }),
              !name.contains("..")
        else { return nil }
        return name
    }

    private func minuteBinding(_ keyPath: WritableKeyPath<ChildSettings, Int>) -> Binding<Date> {
        Binding(
            get: { dateFromMinutes(draft[keyPath: keyPath]) },
            set: { newDate in
                let minutes = minutesFromDate(newDate)
                set { $0[keyPath: keyPath] = minutes }
            }
        )
    }

    private func dateFromMinutes(_ minutes: Int) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: .now)
        return calendar.date(byAdding: .minute, value: minutes, to: start) ?? start
    }

    private func minutesFromDate(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private func dateText(_ milliseconds: Double) -> String {
        Date(timeIntervalSince1970: milliseconds / 1000)
            .formatted(date: .abbreviated, time: .shortened)
    }
}
