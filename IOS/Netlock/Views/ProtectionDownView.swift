import SwiftUI

/// Shown when protection was finished and filtering has stopped: the filter VPN
/// is not running, or the DNS profile was removed or turned off. The lock is
/// applied by the system (every app is shielded), so this screen is the way
/// back: install the profile again, reconnect, or the parent PIN.
struct ProtectionDownView: View {
    @Environment(ProtectionModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var pinRequest: PINRequest?

    var body: some View {
        ZStack {
            ThemeBackdrop()

            VStack(spacing: 18) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(.red)
                    .symbolEffect(.pulse, options: .repeating)

                Text("Protection is off")
                    .font(.title2.bold())

                Text(detail)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 24)

                // Written when the lock was armed, so this is the real start of
                // the outage, not when the app opened.
                if let since = NetlockShared.lockdownArmedAt {
                    Text("Locked since \(since.formatted(date: .abbreviated, time: .shortened)).")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                if model.profileLost {
                    Button {
                        model.noteDNSProfileInstallRequested()
                        model.syncProfileRules()
                        if let url = ProfileInstaller.installURL(workerURL: model.family.workerURL) {
                            openURL(url)
                        }
                    } label: {
                        Label("Install DNS Profile Again", systemImage: "arrow.down.circle")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .setupButton(prominent: true)
                    .padding(.horizontal, 32)
                } else {
                    Button {
                        Task { await model.installDNS() }
                    } label: {
                        Label("Reconnect Filter VPN", systemImage: "arrow.clockwise")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .setupButton(prominent: true)
                    .padding(.horizontal, 32)
                }

                Button("Enter Parent PIN to turn protection off") {
                    pinRequest = PINRequest(
                        title: "Enter your parent PIN to stop protection."
                    ) {
                        if model.profileLost {
                            model.dismissProfileLost()
                        } else {
                            await model.removeDNS()
                        }
                    }
                }
                .font(.footnote.weight(.medium))
                .tint(.secondary)
            }
            .padding(24)
        }
        .pinGate($pinRequest)
    }

    private var detail: String {
        if model.profileLost {
            return "The DNS profile was turned off or removed, so nothing is being filtered. Open the link, then install the profile in Settings. Apps stay locked until it is back."
        }
        if model.vpnConnected {
            return "Another VPN is running, so DNS filtering has stopped. Apps stay locked until Netlock's filter is back."
        }
        return "The filter VPN is not connected, so nothing is being filtered. Apps stay locked until it reconnects."
    }
}
