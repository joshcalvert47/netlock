import SwiftUI

// MARK: - Palette

/// The same colours as the child app: a deep navy field with a pale blue
/// shield. Blue carries the healthy state, orange warns and red reports a gap.
enum Theme {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.42, green: 0.66, blue: 1.00, alpha: 1)
            : UIColor(red: 0.15, green: 0.40, blue: 0.92, alpha: 1)
    })

    static let accentSoft = Color(red: 0.60, green: 0.76, blue: 1.00)
    static let navy = Color(red: 0.05, green: 0.09, blue: 0.24)
    static let orange = Color.orange
    static let red = Color.red

    static let ink = Color.primary
    static let body = Color.secondary
    static let hairline = Color.primary.opacity(0.08)
    static let track = Color.primary.opacity(0.10)
    static let surface = Color(.secondarySystemBackground)

    static let card = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.09, green: 0.13, blue: 0.27, alpha: 1)
            : UIColor.white
    })

    static let cardLine = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.12)
            : UIColor(red: 0.84, green: 0.88, blue: 0.96, alpha: 1)
    })

    static let cardEdge = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.05, green: 0.08, blue: 0.18, alpha: 1)
            : UIColor(red: 0.80, green: 0.85, blue: 0.94, alpha: 1)
    })

    static let corner: CGFloat = 16

    static let background = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.03, green: 0.06, blue: 0.17, alpha: 1)
            : UIColor(red: 0.90, green: 0.94, blue: 1.00, alpha: 1)
    })

    static let backgroundTop = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.07, green: 0.12, blue: 0.30, alpha: 1)
            : UIColor(red: 0.93, green: 0.96, blue: 1.00, alpha: 1)
    })
}

// MARK: - Backdrop

struct ThemeBackdrop: View {
    var body: some View {
        ZStack {
            Theme.background
            LinearGradient(
                colors: [Theme.backgroundTop, Theme.accentSoft.opacity(0.45)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}

extension View {
    func themeBackdrop() -> some View {
        background { ThemeBackdrop() }
    }
}

// MARK: - Surfaces

private struct SectionCardModifier: ViewModifier {
    var cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content
            .background(shape.fill(Theme.card))
            .background {
                shape
                    .fill(Theme.cardEdge)
                    .offset(y: 3)
            }
            .overlay(shape.strokeBorder(Theme.cardLine, lineWidth: 2))
    }
}

extension View {
    /// The shared panel treatment for every card and tile.
    func sectionCard(cornerRadius: CGFloat = Theme.corner) -> some View {
        modifier(SectionCardModifier(cornerRadius: cornerRadius))
    }

    /// Liquid Glass on iOS 26, a thin material before it, for small controls.
    @ViewBuilder
    func glassControl(cornerRadius: CGFloat = 14) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: .rect(cornerRadius: cornerRadius))
        } else {
            background(
                .regularMaterial,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 1)
            )
        }
    }
}

// MARK: - Buttons

struct GlassButtonStyle: ButtonStyle {
    var prominent = true
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(prominent ? Color.white : (tint ?? Theme.ink))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 18)
            .background { background }
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }

    @ViewBuilder
    private var background: some View {
        if #available(iOS 26.0, *) {
            if prominent {
                Color.clear.glassEffect(
                    .regular.tint(tint ?? Theme.accent).interactive(),
                    in: .rect(cornerRadius: Theme.corner)
                )
            } else {
                Color.clear.glassEffect(
                    .regular.interactive(),
                    in: .rect(cornerRadius: Theme.corner)
                )
            }
        } else if prominent {
            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                .fill(tint ?? Theme.accent)
        } else {
            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                .fill(.regularMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                )
        }
    }
}
