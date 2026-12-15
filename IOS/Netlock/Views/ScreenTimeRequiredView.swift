import FamilyControls
import SwiftUI

/// Shown when Screen Time access has been turned off in Settings. Every lock in
/// the app runs on that access, so without it there is nothing to enforce — the
/// one honest thing to do is stop pretending and hand the parent the way back.
struct ScreenTimeRequiredView: View {
    @Environment(ProtectionModel.self) private var model

    var body: some View {
        ZStack {
            ThemeBackdrop()

            VStack(spacing: 18) {
                Image(systemName: "hourglass.badge.xmark")
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(.red)

                Text("Screen Time access is off")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)

                Text("Everything Netlock enforces — the phone lock, app locks, browser blocking and VPN app removal — runs on Screen Time. With it turned off in Settings, nothing is being protected.")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 24)

                Button {
                    Task { await model.authorize(as: .individual) }
                } label: {
                    Label("Restore Screen Time Access", systemImage: "checkmark.shield")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .setupButton(prominent: true)
                .padding(.horizontal, 32)

                if model.authorizationStatus == .denied {
                    // After a "Don't Allow" iOS will not show its prompt again,
                    // so the button above cannot do anything. Settings is the
                    // only way back.
                    VStack(spacing: 10) {
                        Text("iOS will not ask again. Turn Netlock back on in Settings, then return here.")
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        SettingsPathRow(target: .screenTimeAccess)
                    }
                    .padding(.horizontal, 24)
                } else {
                    Button("Set up for a child") {
                        Task { await model.authorize(as: .child) }
                    }
                    .font(.subheadline.weight(.medium))
                }

                Text("A Screen Time passcode is what stops this switch being used. Netlock cannot set one for you.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 32)
                    .padding(.top, 4)
            }
            .padding(24)
        }
    }
}
