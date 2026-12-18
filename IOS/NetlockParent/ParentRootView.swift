import SwiftUI
import UIKit

@main
struct NetlockParentApp: App {
    @State private var model = ParentModel()

    var body: some Scene {
        WindowGroup {
            ParentRootView()
                .environment(model)
        }
    }
}

struct ParentRootView: View {
    @Environment(ParentModel.self) private var model

    @State private var showAdd = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            Group {
                if model.token == nil {
                    emptyState
                } else {
                    childrenList
                }
            }
            .navigationTitle("Netlock Parent")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add a child")
                }
            }
            .sheet(isPresented: $showAdd) {
                AddChildView()
            }
            .sheet(isPresented: $showSettings) {
                ParentSettingsView()
            }
            .alert(
                "Netlock Parent",
                isPresented: Binding(
                    get: { model.message != nil && !showAdd && !showSettings },
                    set: { if !$0 { model.message = nil } }
                )
            ) {
                Button("OK", role: .cancel) { model.message = nil }
            } message: {
                Text(model.message ?? "")
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No children yet", systemImage: "person.2")
        } description: {
            Text("On the child's iPhone open Netlock, go to Settings, then Family link, then Link to a Parent. Type the code here.")
        } actions: {
            Button("Add a Child") { showAdd = true }
                .buttonStyle(.borderedProminent)
        }
    }

    private var childrenList: some View {
        List {
            if model.children.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No children yet", systemImage: "person.2")
                    } description: {
                        Text("Tap + to add a child phone.")
                    } actions: {
                        Button("Add a Child") { showAdd = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            } else {
                Section {
                    ForEach(model.children) { child in
                        NavigationLink {
                            ChildDetailView(childId: child.childId)
                        } label: {
                            ChildRow(child: child)
                        }
                    }
                } footer: {
                    Text("Tap a child to see its state and change its settings. Pull down to refresh.")
                }
            }
        }
        .refreshable { await model.refresh() }
        .task {
            await model.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                await model.refresh()
            }
        }
    }
}

private struct ChildRow: View {
    let child: ChildRecord

    private var tint: Color {
        if child.status.revoked == true { return .red }
        if child.status.paused == true { return .orange }
        return child.status.isHealthy ? .green : .secondary
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "iphone")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(child.name)
                    .font(.system(size: 16, weight: .semibold))
                Text(child.deviceText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text(child.status.stateText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint)
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(child.status.lastSeenText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Add a child

struct AddChildView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var code = ""
    @State private var parentName = UIDevice.current.name
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("On the child's iPhone open Netlock, go to Settings, then Family link, then Link to a Parent. Type the 8-character code here.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Code from the child phone") {
                    TextField("ABCD2345", text: $code)
                        .font(.system(size: 26, weight: .bold, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.center)
                        .onChange(of: code) { _, value in
                            let cleaned = value.uppercased().filter { $0.isLetter || $0.isNumber }
                            code = String(cleaned.prefix(8))
                        }
                }

                Section("This parent phone") {
                    TextField("Parent name", text: $parentName)
                }

                Section {
                    Button {
                        Task {
                            isWorking = true
                            let ok = await model.claim(code: code, parentName: parentName)
                            isWorking = false
                            if ok { dismiss() }
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if isWorking {
                                ProgressView()
                            } else {
                                Text("Add Child").bold()
                            }
                            Spacer()
                        }
                    }
                    .disabled(code.count != 8 || isWorking)
                }

                if let message = model.message {
                    Section {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Add a Child")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Parent settings

struct ParentSettingsView: View {
    @Environment(ParentModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var showDisconnect = false

    var body: some View {
        NavigationStack {
            Form {
                if model.isPaired {
                    Section {
                        Button("Disconnect This Parent Phone", role: .destructive) {
                            showDisconnect = true
                        }
                    } footer: {
                        Text("This forgets the parent link on this phone. Children stay linked until you unlink them on the child phone or pair them again.")
                    }
                }

                Section("What the server stores") {
                    Text("The family server stores the link between this phone and each child phone, the settings you change, and the small status each child phone reports (filter on or off, counts, last seen). It never stores browsing history or the pages a child opens.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if let message = model.message {
                    Section {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog(
                "Disconnect this parent phone?",
                isPresented: $showDisconnect,
                titleVisibility: .visible
            ) {
                Button("Disconnect", role: .destructive) {
                    model.disconnect()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Children stay linked until you unlink them on the child phone or pair them again.")
            }
        }
    }
}
