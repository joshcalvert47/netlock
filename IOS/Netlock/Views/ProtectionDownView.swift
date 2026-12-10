import SwiftUI

/// Shown when protection was finished and the filter VPN is no longer running.
/// The lock is applied by the system (every app is shielded), so this screen is
/// the only thing Netlock can offer: reconnect, or the parent PIN.
struct ProtectionDownView: View {
    @Environment(ProtectionModel.self) private var model
    @State private var pinRequest: PINRequest?

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()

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

                // Written from the VPN extension when iOS stopped the tunnel, so
                // this is the real start of the outage, not when the app opened.
                if let since = NetlockShared.lockdownArmedAt {
                    Text("Locked since \(since.formatted(date: .abbreviated, time: .shortened)).")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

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

                Button("Enter Parent PIN to turn protection off") {
                    pinRequest = PINRequest(
                        title: "Enter your parent PIN to stop protection."
                    ) {
                        await model.removeDNS()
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
        if model.vpnConnected {
            return "Another VPN is running, so DNS filtering has stopped. Apps stay locked until Netlock's filter is back."
        }
        return "The filter VPN is not connected, so nothing is being filtered. Apps stay locked until it reconnects."
    }
}
