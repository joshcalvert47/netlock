import SwiftUI

/// Protection for the parent's own phone. One simple page with the dashboard
/// and controls. No PIN prompts and no settings.
struct ParentProtectionView: View {
    @Environment(ProtectionModel.self) private var model
    @Environment(\.openURL) private var openURL

    private var mascotMood: MascotFace.Mood {
        switch model.score {
        case 85...: .happy
        case 45..<85: .calm
        default: .worried
        }
    }

    private var vpnStatus: String {
        if model.dnsEnabled { return "On" }
        if model.profileDNSActive { return "DNS profile" }
        if model.filterPaused { return "Paused" }
        if model.vpnConnected || model.otherVPNAllowed { return "Other VPN" }
        if model.tunnelConnecting { return "Connecting" }
        return model.dnsInstalled ? "Off" : "Not set up"
    }

    private var profileStatus: String {
        if model.profileDNSActive { return "Active" }
        if model.dnsProfileSeen { return model.dnsEnabled ? "Installed" : "Not active" }
        if model.dnsProfileInstallRequested { return "Not confirmed" }
        return "Not installed"
    }

    private var dnsFilterStatus: String {
        if model.profileDNSActive { return "DNS profile" }
        if model.dnsEnabled { return "Filter VPN" }
        return "None"
    }

    var body: some View {
        ParentScreenScaffold(
            symbol: "shield.lefthalf.filled",
            title: "Protection",
            subtitle: "\(model.activeLayers) of 5 layers active",
            isRefreshing: false,
            onRefresh: { Task { await model.refresh() } }
        ) {
            statusCard
            notices
            controlsCard
            dnsProfileCard
            safariCard
        }
        .refreshable { await model.reload() }
        .task { await model.refresh() }
    }

    // MARK: - Dashboard

    private var statusCard: some View {
        ParentCard {
            HStack(spacing: 18) {
                ScoreRing(score: model.score)

                Text(model.summary)
                    .font(.system(.body, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                MascotFace(mood: mascotMood, size: 40)
            }
        }
    }

    @ViewBuilder
    private var notices: some View {
        if model.hasLoaded, !model.isAuthorized {
            ParentCard {
                ParentNoticeCard(
                    symbol: "hourglass",
                    tint: ParentTheme.orange,
                    title: "Screen Time access is off",
                    message: "The adult filter and app locks are paused until access is turned back on in the Settings app."
                )
            }
        }

        if model.vpnConnected || model.otherVPNAllowed {
            ParentCard {
                ParentNoticeCard(
                    symbol: "exclamationmark.triangle.fill",
                    tint: ParentTheme.orange,
                    title: "Another VPN is on",
                    message: model.profileDNSActive
                        ? "DNS lookups stay filtered by the DNS profile."
                        : (model.allowOtherVPN
                            ? "It can run for 1 hour, then Netlock reconnects the filter."
                            : "Netlock is reconnecting the filter.")
                )
            }
        } else if model.isProtectionDown {
            ParentCard {
                ParentNoticeCard(
                    symbol: "exclamationmark.triangle.fill",
                    tint: ParentTheme.orange,
                    title: "Protection is down",
                    message: "The filter VPN is off. Turn it back on below."
                )
            }
        }
    }

    // MARK: - Controls

    private var controlsCard: some View {
        ParentCardGroup(
            title: "Controls",
            footer: "These switches apply to this phone right away."
        ) {
            ParentCardToggle(
                symbol: "lock.shield.fill",
                title: "Filter VPN",
                subtitle: "\(vpnStatus) · Filters DNS in every app",
                isOn: filterBinding
            )

            Divider()

            ParentCardToggle(
                symbol: "hand.raised.fill",
                title: "Adult content",
                subtitle: "Blocks adult sites in apps and Safari",
                isOn: adultFilterBinding,
                isEnabled: model.isAuthorized
            )

            Divider()

            ParentCardToggle(
                symbol: "eye.slash.fill",
                title: "Skin filter",
                subtitle: "Greys out skin in images in Safari",
                isOn: skinFilterBinding,
                isEnabled: model.isAuthorized
            )

            Divider()

            ParentCardToggle(
                symbol: "lock.fill",
                title: "Lock selected apps",
                subtitle: "Selected apps cannot be opened",
                isOn: appsLockedBinding,
                isEnabled: model.isAuthorized
            )

            Divider()

            ParentCardToggle(
                symbol: "trash.slash",
                title: "Stop app uninstalling",
                subtitle: "Apps cannot be deleted from this phone",
                isOn: appUninstallBlockedBinding,
                isEnabled: model.isAuthorized
            )

            Divider()

            ParentCardToggle(
                symbol: "arrow.down.app",
                title: "Block new app installs",
                subtitle: "New apps cannot be installed on this phone",
                isOn: appInstallsBlockedBinding,
                isEnabled: model.isAuthorized
            )
        }
    }

    private var dnsProfileCard: some View {
        ParentCardGroup(
            title: "DNS profile",
            footer: "Keeps DNS filtered when the filter VPN is off, or while another VPN leaves DNS alone."
        ) {
            ParentStatusRow(
                symbol: "checkmark.shield",
                title: "Profile",
                value: profileStatus,
                isOn: model.profileDNSActive
            )

            Divider()

            ParentStatusRow(
                symbol: "arrow.triangle.2.circlepath",
                title: "DNS filter in use",
                value: dnsFilterStatus,
                isOn: model.dnsProtected
            )

            Divider()

            Button {
                model.noteDNSProfileInstallRequested()
                if let url = ProfileInstaller.installURL(workerURL: model.family.workerURL) {
                    openURL(url)
                }
            } label: {
                ParentCardRow(
                    symbol: "arrow.down.circle",
                    title: model.dnsProfileConfirmed ? "Reinstall DNS profile" : "Install DNS profile",
                    showsChevron: false
                )
            }
            .buttonStyle(ParentPressableStyle())

            Divider()

            Button {
                Task { await model.verifyDNSProfile() }
            } label: {
                ParentCardRow(
                    symbol: "arrow.clockwise",
                    title: "Check DNS profile now",
                    showsChevron: false
                )
            }
            .buttonStyle(ParentPressableStyle())
            .disabled(model.isWorking)
        }
    }

    private var safariCard: some View {
        ParentCardGroup(
            title: "Safari extensions",
            footer: model.safariExtensionsOff
                ? "Turn on both extensions in Safari. Set each one to Allow on All Websites."
                : "Both extensions are on. In Safari settings, set each one to Allow on All Websites."
        ) {
            SafariExtensionRows()

            if model.safariExtensionsOff, model.isAuthorized {
                Divider()
                ParentNoticeCard(
                    symbol: "lock.fill",
                    title: "Safari switch is off",
                    message: "Turn off Screen Time access, turn the extension on, then allow access again."
                )
            }
        }
    }

    // MARK: - Bindings

    private var filterBinding: Binding<Bool> {
        Binding(
            get: { model.dnsInstalled && !model.filterPaused },
            set: { value in
                Task { await model.setFilterVPN(value) }
            }
        )
    }

    private var adultFilterBinding: Binding<Bool> {
        Binding(
            get: { model.adultFilterOn },
            set: { value in
                Task { await model.setAdultFilter(value) }
            }
        )
    }

    private var skinFilterBinding: Binding<Bool> {
        Binding(
            get: { model.skinFilterOn },
            set: { value in model.setSkinFilter(value) }
        )
    }

    private var appsLockedBinding: Binding<Bool> {
        Binding(
            get: { model.appsShielded },
            set: { value in
                Task { await model.setAppsLocked(value) }
            }
        )
    }

    private var appUninstallBlockedBinding: Binding<Bool> {
        Binding(
            get: { model.appRemovalBlocked },
            set: { value in
                Task { await model.setAppRemovalBlocked(value) }
            }
        )
    }

    private var appInstallsBlockedBinding: Binding<Bool> {
        Binding(
            get: { model.appInstallsBlocked },
            set: { value in
                Task { await model.setAppInstallsBlocked(value) }
            }
        )
    }
}
