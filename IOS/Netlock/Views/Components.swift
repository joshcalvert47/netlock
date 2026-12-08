import SwiftUI

// MARK: - Motion

/// Presses shrink the control slightly, the way Duolingo and Apple's own
/// buttons respond, so every tap feels acknowledged before it navigates.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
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
        case 85...: .green
        case 45..<85: .orange
        default: .red
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(.quaternary, lineWidth: 10)

            Circle()
                .trim(from: 0, to: CGFloat(min(max(score, 0), 100)) / 100)
                .stroke(
                    AngularGradient(
                        colors: [color.opacity(0.55), color],
                        center: .center,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(270)
                    ),
                    style: StrokeStyle(lineWidth: 10, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.15), value: score)

            VStack(spacing: 0) {
                Text("\(score)")
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(score)))
                    .animation(.snappy, value: score)
                Text("of 100")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 112, height: 112)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Protection score \(score) of 100")
    }
}

/// The setup actions: a rounded Liquid Glass capsule on iOS 26+, and the same
/// capsule shape in the older bordered styles on releases without glass.
struct SetupButtonStyle: ViewModifier {
    var prominent = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                content
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
            } else {
                content
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
            }
        } else if prominent {
            content
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        } else {
            content
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(.primary)
        }
    }
}

extension View {
    /// Rounded, glassy treatment for the setup actions.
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
    var tint: Color = .accentColor

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 28, height: 28)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A read-only row that reports what the system says, rather than a switch.
struct StatusRow: View {
    let symbol: String
    var tint: Color = .accentColor
    let title: String
    let value: String
    /// Drives the colour of the value: green when the thing is working, red when
    /// it isn't, secondary when the row is just information.
    var isOn: Bool? = nil

    private var valueColor: Color {
        switch isOn {
        case true: .green
        case false: .red
        case nil: .secondary
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            SymbolTile(symbol: symbol, tint: tint)
            Text(title)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(valueColor)
                .contentTransition(.opacity)
                .animation(.snappy, value: isOn)
        }
        .accessibilityElement(children: .combine)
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
                    .font(.subheadline.weight(.semibold))
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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
                .fill(.green.opacity(0.12))
                .frame(width: 112, height: 112)
                .scaleEffect(appeared ? 1 : 0.7)

            Circle()
                .strokeBorder(.green.opacity(0.25), lineWidth: 1)
                .frame(width: 112, height: 112)
                .scaleEffect(appeared ? 1 : 0.85)

            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 46, weight: .semibold))
                .foregroundStyle(.green)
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
