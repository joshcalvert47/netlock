import SwiftUI
import UIKit

// MARK: - Swipe back

/// Keeps the left-edge swipe-back gesture on when a screen hides the
/// navigation bar. SwiftUI turns the gesture off with the bar.
private struct ParentSwipeBackEnabler: UIViewControllerRepresentable {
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
    func parentSwipeToGoBack() -> some View {
        background(ParentSwipeBackEnabler().frame(width: 0, height: 0))
    }
}

// MARK: - Motion

struct ParentPressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: ParentTheme.cornerSmall, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.06 : 0))
            )
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.7), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light, intensity: 0.45), trigger: configuration.isPressed) { _, pressed in pressed }
    }
}

// MARK: - Rows

struct ParentSymbolTile: View {
    let symbol: String
    var tint: Color = ParentTheme.accent

    var body: some View {
        Image(systemName: symbol)
            .font(.system(.subheadline, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: 32, height: 32)
            .background(
                tint.opacity(0.14),
                in: RoundedRectangle(cornerRadius: ParentTheme.cornerSmall, style: .continuous)
            )
            .accessibilityHidden(true)
    }
}

/// A read-only row that reports what the child phone says.
struct ParentStatusRow: View {
    let symbol: String
    var tint: Color = ParentTheme.accent
    let title: String
    let value: String
    var isOn: Bool? = nil

    private var valueColor: Color {
        switch isOn {
        case true: ParentTheme.accent
        case false: ParentTheme.red
        case nil: ParentTheme.body
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            ParentSymbolTile(symbol: symbol, tint: tint)
            Text(title)
                .font(.system(.callout, weight: .bold))
                .foregroundStyle(ParentTheme.ink)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(.subheadline, weight: .bold))
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
                .contentTransition(.opacity)
                .animation(.snappy, value: isOn)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ParentNoticeCard: View {
    let symbol: String
    var tint: Color = .orange
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ParentSymbolTile(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
                Text(message)
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ParentStatusBadge: View {
    let text: String
    var tint: Color = ParentTheme.accent

    var body: some View {
        Text(text.uppercased())
            .font(.system(.caption, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

struct ParentSectionTitle: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(.title3, weight: .bold))
                .foregroundStyle(ParentTheme.ink)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .font(.system(.footnote, weight: .bold))
                    .foregroundStyle(ParentTheme.body)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(ParentTheme.track, in: Capsule())
            }
        }
        .padding(.horizontal, 4)
    }
}

struct ParentCircleIconButton: View {
    let symbol: String
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                        .tint(ParentTheme.accent)
                } else {
                    Image(systemName: symbol)
                        .font(.system(.callout, weight: .bold))
                        .foregroundStyle(ParentTheme.accent)
                }
            }
            .frame(width: 44, height: 44)
            .parentGlassControl(cornerRadius: 22)
        }
        .buttonStyle(ParentPressableStyle())
        .tint(ParentTheme.accent)
    }
}

// MARK: - Cards

struct ParentCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .parentSectionCard()
    }
}

struct ParentCardGroup<Content: View>: View {
    let title: String
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(.title3, weight: .bold))
                .foregroundStyle(ParentTheme.ink)
                .padding(.horizontal, 4)

            ParentCard {
                content
            }

            if let footer {
                Text(footer)
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

struct ParentCardRow: View {
    let symbol: String
    var tint: Color = ParentTheme.accent
    let title: String
    var value: String?
    var valueTint: Color = ParentTheme.body
    var showsChevron = true

    var body: some View {
        HStack(spacing: 12) {
            ParentSymbolTile(symbol: symbol, tint: tint)
            Text(title)
                .font(.system(.callout, weight: .bold))
                .foregroundStyle(ParentTheme.ink)
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(valueTint)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(.footnote, weight: .bold))
                    .foregroundStyle(ParentTheme.body.opacity(0.6))
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .animation(.snappy, value: value)
    }
}

struct ParentCardToggle: View {
    let symbol: String
    var tint: Color = ParentTheme.accent
    let title: String
    var subtitle: String?
    @Binding var isOn: Bool
    var isEnabled = true

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                ParentSymbolTile(symbol: symbol, tint: tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(.callout, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(.caption, weight: .semibold))
                            .foregroundStyle(ParentTheme.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .tint(ParentTheme.accent)
        .disabled(!isEnabled)
        .sensoryFeedback(.selection, trigger: isOn)
    }
}

/// A text field row in the same shape as the rest of the cards.
struct CardField: View {
    let symbol: String
    var tint: Color = ParentTheme.accent
    let placeholder: String
    @Binding var text: String
    var capitalization: TextInputAutocapitalization = .never
    var keyboardType: UIKeyboardType = .URL

    var body: some View {
        HStack(spacing: 12) {
            ParentSymbolTile(symbol: symbol, tint: tint)
            TextField(placeholder, text: $text)
                .font(.system(.callout, weight: .semibold))
                .textInputAutocapitalization(capitalization)
                .autocorrectionDisabled()
                .keyboardType(keyboardType)
        }
    }
}

/// A search box in the card style, used to filter long app and activity lists.
struct ParentSearchField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(ParentTheme.body)
                .accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .font(.system(.subheadline, weight: .semibold))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            ParentTheme.track.opacity(0.6),
            in: RoundedRectangle(cornerRadius: ParentTheme.cornerSmall, style: .continuous)
        )
    }
}

// MARK: - Card entrance

/// Subtle fade and rise for a card when its screen first opens. The parent's
/// reduce motion setting turns it off.
private struct ParentEntranceModifier: ViewModifier {
    let index: Int
    let appeared: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(appeared || reduceMotion ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 12)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.3).delay(Double(min(index, 6)) * 0.05),
                value: appeared
            )
    }
}

extension View {
    func parentEntrance(_ index: Int, appeared: Bool, reduceMotion: Bool) -> some View {
        modifier(ParentEntranceModifier(index: index, appeared: appeared, reduceMotion: reduceMotion))
    }
}

// MARK: - Scafolds

/// The pinned top bar shared by every parent tab.
struct ParentTopBar: View {
    let symbol: String
    let title: String
    var subtitle: String?
    var tint: Color = ParentTheme.accent
    var isRefreshing = false
    var onRefresh: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: ParentTheme.cornerSmall, style: .continuous)
                    .fill(tint.opacity(0.16))
                Image(systemName: symbol)
                    .font(.system(.title3, weight: .semibold))
                    .foregroundStyle(tint)
                    .symbolEffect(.bounce, value: title)
            }
            .frame(width: 46, height: 46)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.title, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(ParentTheme.body)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                }
            }
            .animation(.snappy, value: subtitle)

            Spacer(minLength: 8)

            if let onRefresh {
                ParentCircleIconButton(symbol: "arrow.clockwise", isBusy: isRefreshing, action: onRefresh)
                    .disabled(isRefreshing)
                    .accessibilityLabel("Reload children")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }
}

struct ParentScreenScaffold<Content: View>: View {
    let symbol: String
    let title: String
    var subtitle: String
    var tint: Color = ParentTheme.accent
    var spacing: CGFloat = 20
    var isRefreshing = false
    var onRefresh: (() -> Void)?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            ParentTopBar(
                symbol: symbol,
                title: title,
                subtitle: subtitle,
                tint: tint,
                isRefreshing: isRefreshing,
                onRefresh: onRefresh
            )

            ScrollView {
                LazyVStack(alignment: .leading, spacing: spacing) {
                    content
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 32)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .parentThemeBackdrop()
        .toolbar(.hidden, for: .navigationBar)
        .parentSwipeToGoBack()
    }
}

/// The bar every pushed parent screen wears: back control, icon tile, title and
/// subtitle. Shared by the detail scaffold and the blocked apps screen, so both
/// pages have the same header.
struct ParentDetailHeader: View {
    let symbol: String
    let title: String
    var subtitle: String
    var tint: Color = ParentTheme.accent
    var isRefreshing = false
    var onBack: () -> Void
    var onRefresh: (() -> Void)? = nil
    var refreshLabel = "Reload child"

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(.callout, weight: .bold))
                    .foregroundStyle(ParentTheme.accent)
                    .frame(width: 44, height: 44)
                    .parentGlassControl(cornerRadius: 22)
            }
            .buttonStyle(ParentPressableStyle())
            .accessibilityLabel("Back")

            ZStack {
                RoundedRectangle(cornerRadius: ParentTheme.cornerSmall, style: .continuous)
                    .fill(tint.opacity(0.16))
                Image(systemName: symbol)
                    .font(.system(.title3, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 46, height: 46)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.title2, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(subtitle)
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(ParentTheme.body)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if let onRefresh {
                ParentCircleIconButton(symbol: "arrow.clockwise", isBusy: isRefreshing, action: onRefresh)
                    .disabled(isRefreshing)
                    .accessibilityLabel(refreshLabel)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }
}

/// A pushed screen with a back button in the same bar as the tabs.
struct ParentDetailScaffold<Content: View>: View {
    let symbol: String
    let title: String
    var subtitle: String
    var tint: Color = ParentTheme.accent
    var isRefreshing = false
    var onRefresh: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            ParentDetailHeader(
                symbol: symbol,
                title: title,
                subtitle: subtitle,
                tint: tint,
                isRefreshing: isRefreshing,
                onBack: { dismiss() },
                onRefresh: onRefresh
            )

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    content
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 32)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .parentThemeBackdrop()
        .toolbar(.hidden, for: .navigationBar)
        .parentSwipeToGoBack()
    }
}

// MARK: - Parent tab bar

enum ParentTab: Hashable {
    case children
    case protection
    case alerts
    case settings
}

struct ParentTabBar: View {
    @Binding var tab: ParentTab
    var hasAlerts = false
    var showsProtection = false

    var body: some View {
        HStack(spacing: 0) {
            tabButton(.children, "Children", filled: "person.2.fill", outline: "person.2", badge: false)
            if showsProtection {
                tabButton(.protection, "Protection", filled: "shield.lefthalf.filled", outline: "shield", badge: false)
            }
            tabButton(.alerts, "Alerts", filled: "bell.fill", outline: "bell", badge: hasAlerts)
            tabButton(.settings, "Settings", filled: "gearshape.fill", outline: "gearshape", badge: false)
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background {
            ParentTheme.card
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(ParentTheme.cardLine)
                        .frame(height: 1)
                }
                .ignoresSafeArea(edges: .bottom)
        }
        .sensoryFeedback(.selection, trigger: tab)
    }

    private func tabButton(
        _ item: ParentTab,
        _ title: String,
        filled: String,
        outline: String,
        badge: Bool
    ) -> some View {
        let isSelected = tab == item

        return Button {
            guard tab != item else { return }
            tab = item
        } label: {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: isSelected ? filled : outline)
                        .font(.system(.body, weight: .semibold))
                        .frame(height: 20)
                    if badge {
                        Circle()
                            .fill(ParentTheme.red)
                            .frame(width: 8, height: 8)
                            .offset(x: 5, y: -2)
                    }
                }
                Text(title)
                    .font(.system(.caption2, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? ParentTheme.accent : ParentTheme.body)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .animation(.snappy(duration: 0.2), value: isSelected)
    }
}
