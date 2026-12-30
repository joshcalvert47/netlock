import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

// MARK: - Swipe back

/// Keeps the left-edge swipe-back gesture on when a screen hides the
/// navigation bar. SwiftUI turns the gesture off with the bar.
private struct SwipeBackEnabler: UIViewControllerRepresentable {
    final class Controller: UIViewController {
        var onReady: (() -> Void)?

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            onReady?()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onReady?()
        }
    }

    /// Stays alive for the life of the app, so the gesture never falls back
    /// to its default behaviour on the first screen of a stack.
    final class Delegate: NSObject, UIGestureRecognizerDelegate {
        static let shared = Delegate()

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            var responder: UIResponder? = gestureRecognizer.view
            while let current = responder {
                if let nav = current as? UINavigationController {
                    return nav.viewControllers.count > 1
                }
                responder = current.next
            }
            return false
        }
    }

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.onReady = { [weak controller] in
            guard let controller, let nav = controller.navigationController,
                  let gesture = nav.interactivePopGestureRecognizer else { return }
            gesture.delegate = Delegate.shared
            gesture.isEnabled = true
        }
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onReady?()
    }
}

extension View {
    /// Lets a swipe from the left edge go back to the previous screen even when
    /// the navigation bar is hidden.
    func swipeToGoBack() -> some View {
        background(SwipeBackEnabler().frame(width: 0, height: 0))
    }
}

// MARK: - Motion

/// Presses shrink the control slightly, so every tap feels acknowledged before
/// it navigates.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.06 : 0))
            )
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.7), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light, intensity: 0.45), trigger: configuration.isPressed) { _, pressed in pressed }
    }
}

/// Horizontal shake for a rejected PIN.
struct ShakeEffect: GeometryEffect {
    var travelDistance: CGFloat = 8
    var shakesPerUnit: CGFloat = 3
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            CGAffineTransform(
                translationX: travelDistance * sin(animatableData * .pi * shakesPerUnit),
                y: 0
            )
        )
    }
}

// MARK: - Status

struct ScoreRing: View {
    let score: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var color: Color {
        switch score {
        case 85...: Theme.accent
        case 45..<85: Theme.orange
        default: Theme.red
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.track, lineWidth: 13)

            Circle()
                .trim(from: 0, to: CGFloat(min(max(score, 0), 100)) / 100)
                .stroke(
                    AngularGradient(
                        colors: [color.opacity(0.6), color],
                        center: .center,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(270)
                    ),
                    style: StrokeStyle(lineWidth: 13, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.15), value: score)

            VStack(spacing: 0) {
                Text("\(score)")
                    .font(.system(.largeTitle, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(score)))
                    .animation(.snappy, value: score)
                Text("of 100")
                    .font(.system(.caption2, weight: .bold))
                    .foregroundStyle(Theme.body)
            }
        }
        .frame(width: 112, height: 112)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Protection score \(score) of 100")
    }
}

/// The setup actions: a tinted glass capsule for the main step, a plain glass
/// capsule for the rest.
struct SetupButtonStyle: ViewModifier {
    var prominent = false

    func body(content: Content) -> some View {
        content.buttonStyle(GlassButtonStyle(prominent: prominent))
    }
}

extension View {
    /// Thick, rounded treatment for the setup actions.
    func setupButton(prominent: Bool = false) -> some View {
        modifier(SetupButtonStyle(prominent: prominent))
    }
}

/// Where a setting lives in the Settings app, written out as a path.
///
/// iOS has no supported deep link into Settings, and opening the app's own page
/// instead lands on the wrong screen, so the grey area is named rather than faked.
/// If none of the routes open, the written path is raised in an alert, so the row
/// never taps into nothing.
struct SettingsPathRow: View {
    let target: SettingsPath

    @State private var showManualPath = false

    var body: some View {
        Button {
            target.open { showManualPath = true }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                SymbolTile(symbol: target.symbol, tint: .secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(target.title)
                        .font(.subheadline.weight(.semibold))
                    Text(target.path)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.forward.app")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .tint(.primary)
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the Settings app at this screen")
        .alert("Open Settings by hand", isPresented: $showManualPath) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("iOS wouldn't open this screen directly. Go to \(target.path).")
        }
    }
}

// MARK: - Rows

/// A small icon in a soft square, so every row on a layer screen has the same
/// left edge and the same visual weight.
struct SymbolTile: View {
    let symbol: String
    var tint: Color = Theme.accent

    var body: some View {
        Image(systemName: symbol)
            .font(.system(.subheadline, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: 32, height: 32)
            .background(
                tint.opacity(0.14),
                in: RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous)
            )
            .accessibilityHidden(true)
    }
}

/// A read-only row that reports what the system says, rather than a switch.
struct StatusRow: View {
    let symbol: String
    var tint: Color = Theme.accent
    let title: String
    let value: String
    /// Drives the colour of the value: green when the thing is working, red when
    /// it isn't, secondary when the row is just information.
    var isOn: Bool? = nil
    /// A small button shown under the value, for a row that needs fixing.
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    private var valueColor: Color {
        switch isOn {
        case true: Theme.accent
        case false: Theme.red
        case nil: Theme.body
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            SymbolTile(symbol: symbol, tint: tint)
            Text(title)
                .font(.system(.callout, weight: .bold))
                .foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                Text(value)
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(valueColor)
                    .contentTransition(.opacity)
                    .animation(.snappy, value: isOn)
                if let actionTitle, let action {
                    Button(action: action) {
                        Text(actionTitle)
                            .font(.system(.footnote, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Theme.accent.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
        .accessibilityElement(children: action == nil ? .combine : .contain)
    }
}

/// A warning that needs reading, rather than a row that blends in.
struct NoticeCard: View {
    let symbol: String
    var tint: Color = .orange
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            SymbolTile(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Text(message)
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(Theme.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The finished-setup moment, rather than a plain row of checkmarks.
struct CompletionBadge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Theme.accent.opacity(0.12))
                .frame(width: 112, height: 112)
                .scaleEffect(appeared ? 1 : 0.7)

            Circle()
                .strokeBorder(Theme.accent.opacity(0.25), lineWidth: 1)
                .frame(width: 112, height: 112)
                .scaleEffect(appeared ? 1 : 0.85)

            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 46, weight: .bold))
                .foregroundStyle(Theme.accent)
                .symbolEffect(.bounce, value: appeared)
                .scaleEffect(appeared ? 1 : 0.5)
        }
        .opacity(appeared ? 1 : 0)
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.3)) {
                appeared = true
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Setup complete")
    }
}

// MARK: - Search and empty states

/// A rounded search field that matches the card style, with a clear button.
struct SearchField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.track, in: RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous))
    }
}

/// A short, quiet line that fills the gap when a list has nothing in it.
struct EmptyListLine: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            SymbolTile(symbol: symbol, tint: .secondary)
            Text(text)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            Theme.track.opacity(0.5),
            in: RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous)
        )
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Card entrance

/// Fades and lifts a card into place the first time it appears, with a small
/// stagger down the stack. Reduce Motion turns it into a plain fade.
private struct CardEntrance: ViewModifier {
    let index: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 12)
            .onAppear {
                guard !shown else { return }
                if reduceMotion {
                    shown = true
                } else {
                    let delay = Double(min(max(index, 0), 6)) * 0.04
                    withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.22).delay(delay)) {
                        shown = true
                    }
                }
            }
    }
}

extension View {
    /// Subtle fade-and-rise entrance for cards, staggered by position.
    func cardEntrance(index: Int = 0) -> some View {
        modifier(CardEntrance(index: index))
    }
}

// MARK: - QR codes

/// Makes a QR code image from short text, using the built-in Core Image filter.
/// Used for the child's link code and for the parent web page address.
enum QRCode {
    /// Text for the QR code on the child phone. The parent scanner accepts
    /// only text that starts with this prefix.
    static let pairPrefix = "netlock-pair:"

    static let parentWebURL = "https://netlock.jcalv.workers.dev/"

    static func image(from text: String, size: CGFloat = 512) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scale = size / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    /// The 8-character link code inside a scanned pair text, or nil when the
    /// text is not a Netlock pair code.
    static func pairCode(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix(pairPrefix) else { return nil }
        let raw = String(trimmed.dropFirst(pairPrefix.count))
            .uppercased()
            .filter { $0.isLetter || $0.isNumber }
        return raw.count == 8 ? raw : nil
    }

    /// The image shown on the child phone for a link code.
    static func pairImage(for code: String, size: CGFloat = 420) -> UIImage? {
        let clean = code.uppercased().filter { $0.isLetter || $0.isNumber }
        guard clean.count == 8 else { return nil }
        return image(from: pairPrefix + clean, size: size)
    }
}
