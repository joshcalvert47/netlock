import FamilyControls
import SwiftUI

struct ScreenTimeView: View {
    @Environment(ProtectionModel.self) private var model

    private enum PickerTarget: Int, Identifiable {
        case apps, browsers, vpn
        var id: Int { rawValue }

        var title: String {
            switch self {
            case .apps: "Lock Apps"
            case .browsers: "Block Browsers"
            case .vpn: "Block VPN Apps"
            }
        }

        var noun: String {
            switch self {
            case .apps: "apps"
            case .browsers: "browsers"
            case .vpn: "VPN apps"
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
                    footer: "Selected VPN apps can't be opened while Netlock has Screen Time access. A VPN can bypass DNS filtering, so also set Installing Apps to Don't Allow to stop new ones being added."
                ) {
                    Button {
                        choose(.vpn)
                    } label: {
                        CardRow(
                            symbol: "shield.slash",
                            title: "Selected VPN apps",
                            value: "\(model.vpnAppsCount)"
                        )
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(!model.isAuthorized)

                    Divider()

                    StatusRow(
                        symbol: "shield.lefthalf.filled",
                        title: "Blocking VPN apps",
                        value: model.vpnShielded ? "Blocked" : "Not blocked",
                        isOn: model.vpnShielded
                    )

                    Divider()

                    SettingsPathRow(target: .appInstalls)
                }

                if !model.detectedVPNs.isEmpty {
                    CardGroup(
                        title: "VPN apps found",
                        footer: "A VPN app can take DNS away from the filter, so these are blocked the same way browsers are. Apps missing from this list can still be picked above."
                    ) {
                        ForEach(model.detectedVPNs) { app in
                            StatusRow(
                                symbol: app.symbol,
                                title: app.name,
                                value: model.isVPNBlocked(app) ? "Blocked" : "Allowed",
                                isOn: model.isVPNBlocked(app)
                            )
                        }

                        if !model.unblockedVPNs.isEmpty {
                            Divider()

                            Button {
                                model.blockDetectedVPNs()
                                celebration += 1
                            } label: {
                                CardRow(
                                    symbol: "shield.slash",
                                    title: "Block all \(model.detectedVPNs.count) VPN apps",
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

                CardGroup(title: "This app", footer: "Turn this off here before deleting Netlock.") {
                    CardToggle(
                        symbol: "trash.slash",
                        title: "Prevent Netlock from being deleted",
                        isOn: removalBinding,
                        isEnabled: model.isAuthorized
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
                case .vpn:
                    AppPickerSheet(title: target.title, selection: model.vpnSelection) {
                        model.saveVPNSelection($0)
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
