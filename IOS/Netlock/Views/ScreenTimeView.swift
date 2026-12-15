import FamilyControls
import SwiftUI

struct ScreenTimeView: View {
    @Environment(ProtectionModel.self) private var model

    private enum PickerTarget: Int, Identifiable {
        case apps, browsers
        var id: Int { rawValue }

        var title: String {
            switch self {
            case .apps: "Lock Apps"
            case .browsers: "Block Browsers"
            }
        }

        var noun: String {
            switch self {
            case .apps: "apps"
            case .browsers: "browsers"
            }
        }
    }

    @State private var pickerTarget: PickerTarget?
    @State private var newDomain = ""
    @State private var newKeyword = ""
    @State private var pinRequest: PINRequest?
    @State private var celebration = 0

    var body: some View {
        NavigationStack {
            ScreenScaffold(
                symbol: "hourglass",
                title: "Screen Time",
                subtitle: model.isAuthorized
                                            ? "\(controlsOn) of 2 controls on"
                    : "Access is off, so none of these controls can run."
            ) {
                if !model.isAuthorized {
                    CardGroup(
                        title: "Access",
                        footer: "Required for filtering, app locks, browsers and DNS."
                    ) {
                        Button {
                            Task { await model.authorize(as: .individual) }
                        } label: {
                            CardRow(symbol: "checkmark.shield", title: "Allow Screen Time Access")
                        }
                        .buttonStyle(PressableStyle())
                        .tint(.primary)

                        Divider()

                        Button {
                            Task { await model.authorize(as: .child) }
                        } label: {
                            CardRow(symbol: "person.2", title: "Set up for a child")
                        }
                        .buttonStyle(PressableStyle())
                        .tint(.primary)
                    }
                }

                CardGroup(
                    title: "Apps",
                    footer: "Locked apps can't be opened. iOS still allows them to be deleted."
                ) {
                    Button {
                        choose(.apps)
                    } label: {
                        CardRow(
                            symbol: "square.grid.2x2",
                            title: "Selected apps",
                            value: "\(model.lockedAppsCount)"
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(!model.isAuthorized)

                    Divider()

                    CardToggle(
                        symbol: "lock.fill",
                        title: "Lock selected apps",
                        isOn: appsLockedBinding,
                        isEnabled: model.isAuthorized
                    )
                }

                CardGroup(
                    title: "Browsers",
                    footer: "Chrome, Firefox and the rest stay usable. The adult filter and the filter VPN clean their pages, so blocking a browser is optional. Safari is never blocked and is filtered the same way."
                ) {
                    StatusRow(
                        symbol: "globe",
                        title: "Browsers filtered",
                        value: model.browsersFiltered ? "Filtered" : "Not filtered",
                        isOn: model.browsersFiltered
                    )

                    Divider()

                    CardToggle(
                        symbol: "safari.fill",
                        title: "Block other browsers",
                        subtitle: "Optional, on top of filtering",
                        isOn: browsersLockedBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    Button {
                        choose(.browsers)
                    } label: {
                        CardRow(
                            symbol: "hand.raised.fill",
                            title: "Browsers to block",
                            value: "\(model.blockedBrowsersCount)"
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(!model.isAuthorized)
                }

                if !model.detectedBrowsers.isEmpty {
                    CardGroup(
                        title: "Browsers found",
                        footer: "iOS publishes no list of installed apps, so Netlock checks the browsers it knows. Every browser here is filtered, whether or not it is blocked."
                    ) {
                        ForEach(model.detectedBrowsers) { browser in
                            StatusRow(
                                symbol: browser.symbol,
                                title: browser.name,
                                value: model.isBlocked(browser)
                                    ? "Blocked"
                                    : (model.browsersFiltered ? "Filtered" : "Allowed"),
                                isOn: model.isBlocked(browser) || model.browsersFiltered
                            )
                        }

                        if !model.unblockedBrowsers.isEmpty {
                            Divider()

                            Button {
                                model.blockDetectedBrowsers()
                                celebration += 1
                            } label: {
                                CardRow(
                                    symbol: "shield.lefthalf.filled",
                                    title: "Block all \(model.detectedBrowsers.count) browsers",
                                    showsChevron: false
                                )
                                .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(PressableStyle())
                            .disabled(!model.isAuthorized)
                        }
                    }
                }

                CardGroup(
                    title: "VPN",
                    footer: "Netlock's own VPN is the DNS filter. iOS allows one VPN at a time, so another VPN stops it and the lock stays on until it is back. To use a tailnet on purpose, pause the filter on the VPN tab first."
                ) {
                    StatusRow(
                        symbol: "lock.shield",
                        title: "Netlock filter VPN",
                        value: model.filterPaused
                            ? "Paused"
                            : (model.dnsEnabled ? "Connected" : "Off"),
                        isOn: model.dnsEnabled
                    )
                }

                CardGroup(
                    title: "Extra blocked sites",
                    footer: "Up to 50 sites, on top of the built-in filter."
                ) {
                    if model.blockedDomains.isEmpty {
                        Text("Nothing added yet.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(model.blockedDomains, id: \.self) { domain in
                        HStack(spacing: 12) {
                            SymbolTile(symbol: "globe", tint: .secondary)
                            Text(domain)
                                .font(.subheadline)
                            Spacer(minLength: 8)
                            Button {
                                remove(domain)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.body)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(domain)")
                        }
                    }

                    Divider()

                    HStack(spacing: 12) {
                        SymbolTile(symbol: "plus", tint: .secondary)
                        TextField("Add a site", text: $newDomain)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .submitLabel(.done)
                            .onSubmit(addDomain)
                        Button("Add", action: addDomain)
                            .buttonStyle(.borderless)
                            .fontWeight(.semibold)
                            .disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                CardGroup(
                    title: "Keyword filter",
                    footer: "On by default and cannot be turned off. A site with one of these words in its name is blocked. In Safari, a search for a word, or a web image with the word in its link, is blocked too. You can add up to 50 words of your own."
                ) {
                    LabeledContent(
                        "Built-in keywords",
                        value: "\(NetlockShared.defaultKeywords.count), always on"
                    )
                    .font(.subheadline)

                    ForEach(model.userKeywords, id: \.self) { keyword in
                        HStack(spacing: 12) {
                            SymbolTile(symbol: "text.magnifyingglass", tint: .secondary)
                            Text(keyword)
                                .font(.subheadline)
                            Spacer(minLength: 8)
                            Button {
                                removeKeyword(keyword)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.body)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(keyword)")
                        }
                    }

                    Divider()

                    HStack(spacing: 12) {
                        SymbolTile(symbol: "plus", tint: .secondary)
                        TextField("Add a word", text: $newKeyword)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit(addKeyword)
                        Button("Add", action: addKeyword)
                            .buttonStyle(.borderless)
                            .fontWeight(.semibold)
                            .disabled(newKeyword.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                CardGroup(
                    title: "This app",
                    footer: "The first two are on automatically and turning either off needs the parent PIN. The last one only ever makes protection less restrictive, so it needs none."
                ) {
                    CardToggle(
                        symbol: "trash.slash",
                        title: "Prevent Netlock from being deleted",
                        subtitle: "On by default",
                        isOn: removalBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    CardToggle(
                        symbol: "arrow.down.app",
                        title: "Block new app installs",
                        subtitle: "Nothing can be installed from the App Store",
                        isOn: installsBinding,
                        isEnabled: model.isAuthorized
                    )

                    Divider()

                    CardToggle(
                        symbol: "phone.arrow.up.right",
                        title: "Keep Phone and Messages usable",
                        subtitle: "Even while protection is down",
                        isOn: Binding(
                            get: { model.keepEssentialsOn },
                            set: { model.setKeepEssentials($0) }
                        )
                    )
                }
            }
            .refreshable { await model.reload() }
            .sensoryFeedback(.success, trigger: celebration) { _, new in new > 0 }
            .sheet(item: $pickerTarget) { target in
                switch target {
                case .apps:
                    AppPickerSheet(title: target.title, selection: model.appSelection) {
                        model.saveAppSelection($0)
                    }
                case .browsers:
                    AppPickerSheet(title: target.title, selection: model.browserSelection) {
                        model.saveBrowserSelection($0)
                    }
                }
            }
            .pinGate($pinRequest)
            .task { await model.refresh() }
        }
    }

    /// How many of the three Screen Time controls the system reports as on.
    private var controlsOn: Int {
        var count = 0
        if model.appsShielded { count += 1 }
        if model.browsersShielded { count += 1 }
        return count
    }

    // MARK: - Actions

    private func addDomain() {
        guard !newDomain.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.addBlockedDomain(newDomain)
        newDomain = ""
    }

    private func addKeyword() {
        guard !newKeyword.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.addKeyword(newKeyword)
        newKeyword = ""
    }

    private func removeKeyword(_ keyword: String) {
        guard model.pinSet else {
            model.removeKeyword(keyword)
            return
        }
        pinRequest = PINRequest(
            title: "Enter your parent PIN to remove a keyword."
        ) {
            model.removeKeyword(keyword)
        }
    }

    private func remove(_ domain: String) {
        guard model.pinSet else {
            model.removeBlockedDomain(domain)
            return
        }
        pinRequest = PINRequest(
            title: "Enter your parent PIN to remove a blocked site."
        ) {
            model.removeBlockedDomain(domain)
        }
    }

    private func choose(_ target: PickerTarget) {
        guard model.pinSet else {
            pickerTarget = target
            return
        }
        pinRequest = PINRequest(
            title: "Enter your parent PIN to change blocked \(target.noun)."
        ) {
            pickerTarget = target
        }
    }

    private func turnOff(ifNeeded isOff: Bool, title: String, action: @escaping () async -> Void) {
        guard isOff, model.pinSet else {
            Task { await action() }
            return
        }
        pinRequest = PINRequest(title: title) { await action() }
    }

    // MARK: - Bindings

    private var appsLockedBinding: Binding<Bool> {
        Binding(
            get: { model.appsShielded },
            set: { value in
                turnOff(
                    ifNeeded: !value,
                    title: "Enter your parent PIN to unlock apps."
                ) { await model.setAppsLocked(value) }
            }
        )
    }

    private var browsersLockedBinding: Binding<Bool> {
        Binding(
            get: { model.browsersShielded },
            set: { value in
                turnOff(
                    ifNeeded: !value,
                    title: "Enter your parent PIN to allow other browsers."
                ) { await model.setBrowsersLocked(value) }
            }
        )
    }

    private var installsBinding: Binding<Bool> {
        Binding(
            get: { model.appInstallsBlocked },
            set: { value in
                turnOff(
                    ifNeeded: !value,
                    title: "Enter your parent PIN to allow new app installs."
                ) { await model.setAppInstallsBlocked(value) }
            }
        )
    }

    private var removalBinding: Binding<Bool> {
        Binding(
            get: { model.appRemovalBlocked },
            set: { value in
                turnOff(
                    ifNeeded: !value,
                    title: "Enter your parent PIN to allow Netlock to be deleted."
                ) { await model.setAppRemovalBlocked(value) }
            }
        )
    }
}
