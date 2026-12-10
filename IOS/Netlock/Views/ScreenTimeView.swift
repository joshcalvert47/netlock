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
    @State private var pinRequest: PINRequest?
    @State private var celebration = 0

    var body: some View {
        NavigationStack {
            ScreenScaffold(
                symbol: "hourglass",
                title: "Screen Time",
                subtitle: model.isAuthorized
                    ? "\(controlsOn) of 3 controls on"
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
                    footer: "Select every browser except Safari. Safari stays available."
                ) {
                    Button {
                        choose(.browsers)
                    } label: {
                        CardRow(
                            symbol: "globe",
                            title: "Blocked browsers",
                            value: "\(model.blockedBrowsersCount)"
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(!model.isAuthorized)

                    Divider()

                    CardToggle(
                        symbol: "safari.fill",
                        title: "Only Safari",
                        isOn: browsersLockedBinding,
                        isEnabled: model.isAuthorized
                    )
                }

                if !model.detectedBrowsers.isEmpty {
                    CardGroup(
                        title: "Browsers found",
                        footer: "iOS publishes no list of installed apps, so Netlock checks the browsers it knows. A browser that isn't found here has to be picked by hand above."
                    ) {
                        ForEach(model.detectedBrowsers) { browser in
                            StatusRow(
                                symbol: browser.symbol,
                                title: browser.name,
                                value: model.isBlocked(browser) ? "Blocked" : "Allowed",
                                isOn: model.isBlocked(browser)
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
                    footer: "Netlock's own VPN is the DNS filter, and iOS allows only one at a time. A VPN app has to be removed rather than just shielded: its configuration can be switched back on. Blocking new app installs below stops new ones arriving."
                ) {
                    StatusRow(
                        symbol: "lock.shield",
                        title: "Netlock filter VPN",
                        value: model.dnsEnabled ? "Connected" : "Off",
                        isOn: model.dnsEnabled
                    )

                    Divider()

                    StatusRow(
                        symbol: "shield.slash",
                        title: "VPN apps installed",
                        value: vpnStatus,
                        isOn: model.detectedVPNs.isEmpty
                    )

                    if !model.detectedVPNs.isEmpty {
                        Divider()

                        ForEach(model.detectedVPNs) { app in
                            StatusRow(
                                symbol: app.symbol,
                                title: app.name,
                                value: "Remove",
                                isOn: false
                            )
                        }
                    }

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

    private var vpnStatus: String {
        if !model.isAuthorized { return "Needs access" }
        if model.detectedVPNs.isEmpty { return "None installed" }
        return "Remove \(model.detectedVPNs.count)"
    }

    /// How many of the three Screen Time controls the system reports as on.
    private var controlsOn: Int {
        var count = 0
        if model.appsShielded { count += 1 }
        if model.browsersShielded { count += 1 }
        if model.vpnShielded { count += 1 }
        return count
    }

    // MARK: - Actions

    private func addDomain() {
        guard !newDomain.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.addBlockedDomain(newDomain)
        newDomain = ""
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
