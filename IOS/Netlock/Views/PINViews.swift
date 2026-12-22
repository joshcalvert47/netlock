import SwiftUI

/// A destructive change that waits for the parent PIN.
struct PINRequest: Identifiable {
    let id = UUID()
    let title: String
    let action: () async -> Void
}

private struct PINGateModifier: ViewModifier {
    @Binding var request: PINRequest?

    func body(content: Content) -> some View {
        content.sheet(item: $request) { request in
            PINPromptView(title: request.title) {
                await request.action()
            }
        }
    }
}

extension View {
    func pinGate(_ request: Binding<PINRequest?>) -> some View {
        modifier(PINGateModifier(request: request))
    }
}

// MARK: - Entry

/// Verifies an existing PIN, then runs the waiting action.
struct PINPromptView: View {
    let title: String
    let onSuccess: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var digits = ""
    @State private var error: String?
    @State private var shake: CGFloat = 0
    @State private var unlocked = false
    @State private var showRecovery = false
    @State private var requested = false

    private var canAskParent: Bool {
        FamilyLinkController.shared.linked && !unlocked && !requested
    }

    /// No parent phone is linked after an unlink, so do not tell the child to
    /// ask one. Only the PIN can unlock the change then.
    private var caption: String {
        if requested { return "Request sent to your parent." }
        if FamilyLinkController.shared.linked { return "Only a parent can change protection." }
        return "Enter the parent PIN to change protection."
    }

    var body: some View {
        PINEntryScreen(
            label: "Parent PIN",
            icon: "lock.shield.fill",
            prompt: title,
            caption: caption,
            digits: digits,
            error: error,
            success: unlocked ? "Unlocked" : nil,
            shake: shake,
            isEnabled: !unlocked && !requested && !PINStore.shared.isLockedOut,
            recoveryTitle: PINStore.shared.hasRecovery && !unlocked && !requested ? "Use authenticator code" : nil,
            onRecovery: { showRecovery = true },
            askParentTitle: canAskParent ? "Ask parent" : nil,
            onAskParent: askParent,
            onDigit: append,
            onDelete: delete,
            onCancel: { dismiss() }
        )
        .interactiveDismissDisabled()
        .sheet(isPresented: $showRecovery) {
            RecoveryCodeView {
                dismiss()
                await onSuccess()
            }
        }
        .task {
            if PINStore.shared.isLockedOut {
                await showLockout()
            }
        }
        .sensoryFeedback(.success, trigger: unlocked) { _, new in new }
        .sensoryFeedback(.error, trigger: shake) { old, new in new != old }
    }

    private func append(_ digit: Int) {
        guard digits.count < PIN.length else { return }
        error = nil
        digits.append(String(digit))
        guard digits.count == PIN.length else { return }

        let entered = digits
        if PINStore.shared.verify(entered) {
            digits = ""
            withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.3)) {
                unlocked = true
            }
            // Short dwell: the unlock is confirmed by the dots and the haptic,
            // so the waiting action should not sit behind a long animation.
            Task {
                try? await Task.sleep(for: .milliseconds(280))
                dismiss()
                await onSuccess()
            }
        } else {
            digits = ""
            FamilyLinkController.shared.report(
                kind: "pin",
                detail: "Someone entered a wrong PIN on the child phone."
            )
            if PINStore.shared.isLockedOut {
                Task { await showLockout() }
            } else {
                error = "Incorrect PIN."
            }
            withAnimation(.linear(duration: 0.4)) { shake += 1 }
        }
    }

    private func delete() {
        guard !digits.isEmpty else { return }
        digits.removeLast()
    }

    /// Sends the change to the parent phone instead of entering the PIN.
    private func askParent() {
        guard !requested else { return }
        requested = true
        error = nil
        FamilyLinkController.shared.report(
            kind: "request",
            detail: title,
            change: FamilyLinkController.changeRequest(for: title)
        )
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            dismiss()
        }
    }

    /// Keeps the pad disabled while locked out and counts down on screen. The
    /// old version always waited 61 seconds, so a 5-minute lockout looked ready
    /// long before it was.
    private func showLockout() async {
        digits = ""
        while PINStore.shared.isLockedOut {
            let seconds = max(1, Int(PINStore.shared.lockoutRemaining.rounded(.up)))
            error = PINLockout.text(seconds)
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
        }
        error = nil
    }
}

/// Clears the PIN with a code from the parent's authenticator app.
private struct RecoveryCodeView: View {
    let onRecovered: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var error: String?
    @State private var recovered = false
    @State private var lockoutRemaining: TimeInterval = PINStore.shared.recoveryLockoutRemaining

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button("Cancel") { dismiss() }
                Spacer(minLength: 0)
            }

            Image(systemName: "key.horizontal.fill")
                .font(.system(.title, weight: .semibold))
                .foregroundStyle(Theme.accent)

            Text("Use authenticator code")
                .font(.title2.bold())

            Text("Enter the 6-digit code from your authenticator app. This clears the parent PIN so you can set a new one.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextField("6-digit code", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .font(.system(.title2, design: .monospaced, weight: .semibold))
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous))
                .disabled(recovered || lockoutRemaining > 0)
                .onChange(of: code) { _, value in
                    code = String(value.filter(\.isNumber).prefix(6))
                }

            if let error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            } else if lockoutRemaining > 0 {
                Text("Too many attempts. Try again in \(Int(lockoutRemaining.rounded(.up))) seconds.")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            Button {
                submit()
            } label: {
                Text(recovered ? "PIN cleared" : "Clear PIN")
            }
            .buttonStyle(GlassButtonStyle())
            .disabled(code.count != 6 || recovered || lockoutRemaining > 0)

            Spacer(minLength: 0)
        }
        .padding(20)
        .presentationDetents([.medium, .large])
        .task {
            while lockoutRemaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                lockoutRemaining = PINStore.shared.recoveryLockoutRemaining
            }
        }
    }

    private func submit() {
        if PINStore.shared.recoverWithCode(code) {
            recovered = true
            error = nil
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                dismiss()
                await onRecovered()
            }
        } else {
            code = ""
            lockoutRemaining = PINStore.shared.recoveryLockoutRemaining
            error = lockoutRemaining > 0
                ? "Too many attempts. Try again in \(Int(lockoutRemaining.rounded(.up))) seconds."
                : "That code is wrong. Try again."
        }
    }
}

/// Wording shared by both PIN screens.
private enum PINLockout {
    static func text(_ seconds: Int) -> String {
        if seconds < 60 {
            return "Too many attempts. Try again in \(seconds) seconds."
        }
        let minutes = Int((Double(seconds) / 60).rounded(.up))
        return "Too many attempts. Try again in \(minutes) minute\(minutes == 1 ? "" : "s")."
    }
}

/// Sets a new PIN, optionally asking for the current one first.
struct PINSetupView: View {
    let title: String
    var requiresCurrent = false
    let onComplete: () -> Void

    private enum Step {
        case current, create, confirm
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: Step
    @State private var firstEntry = ""
    @State private var digits = ""
    @State private var error: String?
    @State private var shake: CGFloat = 0
    @State private var saved = false

    init(title: String, requiresCurrent: Bool = false, onComplete: @escaping () -> Void) {
        self.title = title
        self.requiresCurrent = requiresCurrent
        self.onComplete = onComplete
        _step = State(initialValue: requiresCurrent ? .current : .create)
    }

    var body: some View {
        PINEntryScreen(
            label: title,
            icon: "person.badge.key.fill",
            prompt: prompt,
            caption: caption,
            digits: digits,
            error: error,
            success: saved ? "PIN saved" : nil,
            shake: shake,
            isEnabled: !saved && !PINStore.shared.isLockedOut,
            onDigit: append,
            onDelete: delete,
            onCancel: { dismiss() }
        )
        .interactiveDismissDisabled()
        .task {
            if PINStore.shared.isLockedOut {
                await showLockout()
            }
        }
        .sensoryFeedback(.success, trigger: saved) { _, new in new }
        .sensoryFeedback(.error, trigger: shake) { old, new in new != old }
    }

    private var prompt: String {
        switch step {
        case .current: "Enter your current PIN."
        case .create: "Choose a \(PIN.length)-digit PIN."
        case .confirm: "Enter it once more."
        }
    }

    private var caption: String {
        switch step {
        case .current: "Confirm it's you before changing the PIN."
        case .create: "Step 1 of 2. This PIN guards every switch in the app."
        case .confirm: "Step 2 of 2. Just to be sure it's typed right."
        }
    }

    private func append(_ digit: Int) {
        guard digits.count < PIN.length else { return }
        error = nil
        digits.append(String(digit))
        guard digits.count == PIN.length else { return }

        let entered = digits
        digits = ""

        switch step {
        case .current:
            if PINStore.shared.verify(entered) {
                advance(to: .create)
            } else if PINStore.shared.isLockedOut {
                FamilyLinkController.shared.report(
                    kind: "pin",
                    detail: "Someone entered a wrong PIN on the child phone."
                )
                Task { await showLockout() }
            } else {
                FamilyLinkController.shared.report(
                    kind: "pin",
                    detail: "Someone entered a wrong PIN on the child phone."
                )
                fail("Incorrect PIN.")
            }

        case .create:
            firstEntry = entered
            advance(to: .confirm)

        case .confirm:
            guard entered == firstEntry else {
                firstEntry = ""
                advance(to: .create)
                fail("Those PINs didn't match.")
                return
            }
            guard PINStore.shared.save(entered) else {
                fail("Couldn't save the PIN.")
                return
            }
            withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.3)) {
                saved = true
            }
            Task {
                try? await Task.sleep(for: .milliseconds(420))
                dismiss()
                onComplete()
            }
        }
    }

    private func delete() {
        guard !digits.isEmpty else { return }
        digits.removeLast()
    }

    private func advance(to step: Step) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) {
            self.step = step
        }
    }

    private func fail(_ message: String) {
        error = message
        withAnimation(.linear(duration: 0.4)) { shake += 1 }
    }

    /// Counts down to the real expiry, so the pad re-enables on time.
    private func showLockout() async {
        digits = ""
        while PINStore.shared.isLockedOut {
            let seconds = max(1, Int(PINStore.shared.lockoutRemaining.rounded(.up)))
            error = PINLockout.text(seconds)
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
        }
        error = nil
    }
}

// MARK: - Screen

/// The passcode screen laid out the way iOS lays out its own: the prompt and
/// dots above, a large keypad below, and Cancel and Delete in the bottom row.
private struct PINEntryScreen: View {
    let label: String
    let icon: String
    let prompt: String
    let caption: String?
    let digits: String
    let error: String?
    let success: String?
    let shake: CGFloat
    let isEnabled: Bool
    var recoveryTitle: String? = nil
    var onRecovery: (() -> Void)? = nil
    var askParentTitle: String? = nil
    var onAskParent: (() -> Void)? = nil
    let onDigit: (Int) -> Void
    let onDelete: () -> Void
    let onCancel: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)

            VStack(spacing: 12) {
                Text(label.uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(0.9)
                    .foregroundStyle(.tertiary)

                Image(systemName: success == nil ? icon : "checkmark.shield.fill")
                    .font(.system(.largeTitle, weight: .semibold))
                    .foregroundStyle(success == nil ? Color.secondary : Color.accentColor)
                    .symbolEffect(.bounce, value: success != nil)
                    .padding(.top, 2)

                Text(prompt)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)

                if let success {
                    Label(success, systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tint)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    PINDots(count: digits.count, length: PIN.length)
                        .modifier(ShakeEffect(animatableData: shake))
                        .transition(.opacity)
                }

                Text(error ?? caption ?? " ")
                    .font(.footnote)
                    .foregroundStyle(error == nil ? Color.secondary : Color.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .animation(.snappy, value: error)

                if let recoveryTitle, let onRecovery {
                    Button(recoveryTitle, action: onRecovery)
                        .font(.subheadline.weight(.semibold))
                        .padding(.top, 4)
                }

                if let askParentTitle, let onAskParent {
                    Button(askParentTitle, action: onAskParent)
                        .font(.subheadline.weight(.semibold))
                        .padding(.top, recoveryTitle == nil ? 4 : 0)
                }
            }
            .padding(.horizontal, 32)
            .frame(maxWidth: 420)
            .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.25), value: success)
            .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: prompt)

            Spacer(minLength: 12)

            PINPad(
                isEnabled: isEnabled,
                onDigit: onDigit,
                onDelete: onDelete,
                onCancel: onCancel
            )
            .frame(maxWidth: 320)

            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop() }
        .presentationBackground(Theme.background)
        .accessibilityElement(children: .contain)
        // A tap on a key is confirmed on the spot, rather than waiting for the
        // sixth digit and the unlock animation.
        .sensoryFeedback(.selection, trigger: digits) { old, new in new.count > old.count }
    }
}

// MARK: - Pieces

enum PIN {
    static let length = 6
}

struct PINDots: View {
    let count: Int
    let length: Int

    var body: some View {
        HStack(spacing: 18) {
            ForEach(0..<length, id: \.self) { index in
                ZStack {
                    Circle()
                        .strokeBorder(.secondary.opacity(0.4), lineWidth: 1.5)
                    // The fill is always present and only changes opacity, so a
                    // digit lands without inserting a view or a bouncy spring.
                    Circle()
                        .fill(.primary)
                        .opacity(index < count ? 1 : 0)
                        .scaleEffect(index < count ? 1 : 0.6)
                }
                .frame(width: 15, height: 15)
            }
        }
        .animation(.easeOut(duration: 0.12), value: count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) of \(length) digits entered")
    }
}

struct PINPad: View {
    let isEnabled: Bool
    let onDigit: (Int) -> Void
    let onDelete: () -> Void
    let onCancel: () -> Void

    /// The letters iOS prints under each digit, like its own passcode pad.
    private let letters: [Int: String] = [
        2: "ABC", 3: "DEF", 4: "GHI", 5: "JKL",
        6: "MNO", 7: "PQRS", 8: "TUV", 9: "WXYZ",
    ]

    var body: some View {
        VStack(spacing: 14) {
            ForEach([1, 4, 7], id: \.self) { start in
                HStack(spacing: 18) {
                    ForEach(start..<(start + 3), id: \.self) { number in
                        key(number)
                    }
                }
            }

            HStack(spacing: 18) {
                Button("Cancel", action: onCancel)
                    .font(.body.weight(.medium))
                    .frame(width: 76, height: 76)
                    .contentShape(Rectangle())
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Cancel")

                key(0)

                Button(action: onDelete) {
                    Image(systemName: "delete.left")
                        .font(.system(.title2, weight: .regular))
                        .frame(width: 76, height: 76)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PINKeyStyle())
                .accessibilityLabel("Delete")
            }
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .animation(.snappy, value: isEnabled)
    }

    private func key(_ number: Int) -> some View {
        Button {
            onDigit(number)
        } label: {
            VStack(spacing: 0) {
                Text("\(number)")
                    .font(.system(.largeTitle, weight: .regular))
                if let letters = letters[number] {
                    Text(letters)
                        .font(.system(.caption2, weight: .semibold))
                        .tracking(1.4)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 76, height: 76)
            // The full cell is tappable, not just the drawn circle: a fast
            // passcode should never lose a digit to a corner tap.
            .contentShape(Rectangle())
        }
        .buttonStyle(PINKeyStyle())
        .accessibilityLabel(letters[number].map { "\(number), \($0)" } ?? "\(number)")
    }
}

private struct PINKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Circle().fill(
                    configuration.isPressed
                        ? Color(.systemFill)
                        : Color(.tertiarySystemFill)
                )
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
