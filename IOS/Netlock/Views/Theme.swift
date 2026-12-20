import SwiftUI

// MARK: - Palette

/// Colours taken from the app icon: a deep navy field with a pale blue shield.
/// They are dynamic, so the app follows the system appearance instead of being
/// pinned to one. Blue carries the healthy state, orange warns and red reports a
/// gap.
enum Theme {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.42, green: 0.66, blue: 1.00, alpha: 1)
            : UIColor(red: 0.15, green: 0.40, blue: 0.92, alpha: 1)
    })

    /// The pale blue of the shield in the icon, for soft fills and glows.
    static let accentSoft = Color(red: 0.60, green: 0.76, blue: 1.00)

    /// The icon's background, used behind glass on the darkest screens.
    static let navy = Color(red: 0.05, green: 0.09, blue: 0.24)

    static let orange = Color.orange
    static let red = Color.red

    static let ink = Color.primary
    static let body = Color.secondary
    static let hairline = Color.primary.opacity(0.08)
    static let track = Color.primary.opacity(0.10)
    /// A plain fill for small round labels that sit on top of the backdrop.
    static let surface = Color(.secondarySystemBackground)

    /// The solid face of a section card. Flat, not translucent: the page wash
    /// shows between the cards, not through them.
    static let card = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.09, green: 0.13, blue: 0.27, alpha: 1)
            : UIColor.white
    })

    /// The outline of a flat card, plus the darker strip under it that gives the
    /// panel a solid edge, the way the reference app draws its sections.
    static let cardLine = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.12)
            : UIColor(red: 0.84, green: 0.88, blue: 0.96, alpha: 1)
    })

    /// The strip under a card. Nothing else uses this colour.
    static let cardEdge = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.05, green: 0.08, blue: 0.18, alpha: 1)
            : UIColor(red: 0.80, green: 0.85, blue: 0.94, alpha: 1)
    })

    /// One corner radius for sections and buttons, so the two read as a set.
    static let corner: CGFloat = 16

    /// The page behind every screen: pale blue in light mode, navy in dark mode,
    /// so the glass panels have something to pick up.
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

/// The soft blue wash every screen sits on. Glass needs a colour under it to
/// look like glass, so this replaces the flat grey grouped background.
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

/// A flat, solid panel with a hard 2pt outline and a strip under the bottom
/// edge: the section look from the reference app, in the app's own blue. Glass
/// is kept for the controls, which stay raised.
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

    /// Liquid Glass on iOS 26, a thin material before it, for small controls
    /// such as round icon buttons.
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

/// The primary action: tinted glass on iOS 26, a solid accent fill before it.
/// The corners match the section cards, so the glass control sits on the flat
/// panel without looking glued on.
struct GlassButtonStyle: ButtonStyle {
    var prominent = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(prominent ? Color.white : Theme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 18)
            .contentShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .background { background }
            .overlay {
                RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? (prominent ? 0.14 : 0.08) : 0))
                    .allowsHitTesting(false)
            }
            .scaleEffect(configuration.isPressed ? 0.955 : 1)
            .brightness(configuration.isPressed ? 0.04 : 0)
            .opacity(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.26, dampingFraction: 0.66), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light, intensity: 0.6), trigger: configuration.isPressed) { _, pressed in pressed }
    }

    @ViewBuilder
    private var background: some View {
        if #available(iOS 26.0, *) {
            if prominent {
                Color.clear.glassEffect(
                    .regular.tint(Theme.accent).interactive(),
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
                .fill(Theme.accent)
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

// MARK: - Progress

/// A slim progress bar in the accent blue, amber while protection needs work and
/// red when it is down.
struct ScoreProgressBar: View {
    let value: Int

    private var tint: Color {
        switch value {
        case 85...: Theme.accent
        case 45..<85: Theme.orange
        default: Theme.red
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.track)

                Capsule()
                    .fill(tint)
                    .frame(width: proxy.size.width * CGFloat(min(max(value, 0), 100)) / 100)
                    .animation(.spring(duration: 0.6, bounce: 0.15), value: value)
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}
