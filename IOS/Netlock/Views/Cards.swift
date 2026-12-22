import SwiftUI

// MARK: - Scaffold

/// The bar every tab wears: the same icon tile, the same type sizes and the same
/// refresh control, pinned above the scroll view so it never moves on scroll.
struct TopBar: View {
    @Environment(ProtectionModel.self) private var model

    let symbol: String
    let title: String
    var subtitle: String?
    var tint: Color = Theme.accent

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous)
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
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(Theme.body)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                }
            }
            .animation(.snappy, value: subtitle)

            Spacer(minLength: 8)

            CircleIconButton(symbol: "arrow.clockwise", isBusy: model.isRefreshing) {
                Task { await model.reload() }
            }
            .disabled(model.isRefreshing)
            .accessibilityLabel("Reload status")
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }
}

/// The look the setup wizard uses, shared with every tab: the pinned top bar and
/// a column of cards on the grouped background, instead of a stock settings list.
struct ScreenScaffold<Content: View>: View {
    let symbol: String
    let title: String
    let subtitle: String
    var tint: Color = Theme.accent
    var spacing: CGFloat = 20
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            TopBar(symbol: symbol, title: title, subtitle: subtitle, tint: tint)

            ScrollView {
                VStack(alignment: .leading, spacing: spacing) {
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
        .themeBackdrop()
        .toolbar(.hidden, for: .navigationBar)
        .swipeToGoBack()
    }
}

// MARK: - Cards

/// The rounded panel every group sits in.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sectionCard()
    }
}

/// A titled card with an optional footer, the setup wizard's group shape.
struct CardGroup<Content: View>: View {
    let title: String
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(.title3, weight: .bold))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 4)

            Card {
                content
            }

            if let footer {
                Text(footer)
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(Theme.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

// MARK: - Rows

/// A card row that opens something, with a value and a chevron on the right.
struct CardRow: View {
    let symbol: String
    var tint: Color = Theme.accent
    let title: String
    var value: String?
    /// Green for on, red for off, secondary for a neutral count.
    var valueTint: Color = Theme.body
    var showsChevron = true

    var body: some View {
        HStack(spacing: 12) {
            SymbolTile(symbol: symbol, tint: tint)
            Text(title)
                .font(.system(.callout, weight: .bold))
                .foregroundStyle(Theme.ink)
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
                    .foregroundStyle(Theme.body.opacity(0.6))
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .animation(.snappy, value: value)
    }
}

/// A switch with the same tiled icon and two-line label as the rest of the cards.
struct CardToggle: View {
    let symbol: String
    var tint: Color = Theme.accent
    let title: String
    var subtitle: String?
    @Binding var isOn: Bool
    var isEnabled = true

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                SymbolTile(symbol: symbol, tint: tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(.callout, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(.caption, weight: .semibold))
                            .foregroundStyle(Theme.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .tint(Theme.accent)
        .disabled(!isEnabled)
        .sensoryFeedback(.selection, trigger: isOn)
    }
}

// MARK: - Dashboard

/// A bold section name with an optional count on the right, the way a heading
/// reads above a group of cards.
struct SectionTitle: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(.title3, weight: .bold))
                .foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .font(.system(.footnote, weight: .bold))
                    .foregroundStyle(Theme.body)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Theme.track, in: Capsule())
            }
        }
        .padding(.horizontal, 4)
    }
}

/// A solid tinted capsule that labels the state of a card at a glance.
struct StatusBadge: View {
    let text: String
    var tint: Color = Theme.accent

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

/// A round, tappable icon that sits beside a greeting or a title.
struct CircleIconButton: View {
    let symbol: String
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Theme.accent)
                } else {
                    Image(systemName: symbol)
                        .font(.system(.callout, weight: .bold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .frame(width: 44, height: 44)
            .glassControl(cornerRadius: 22)
        }
        .buttonStyle(PressableStyle())
        .tint(Theme.accent)
    }
}

/// A half-width card: a bold icon badge, a thick title, a short status line and
/// a solid capsule reading the state, so the layers scan as a colourful grid.
struct LayerTile: View {
    let symbol: String
    let title: String
    var detail: String? = nil
    let status: String
    let isOn: Bool

    private var tint: Color { isOn ? Theme.accent : Theme.orange }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: Theme.cornerSmall, style: .continuous)
                        .fill(tint.opacity(0.16))
                    Image(systemName: symbol)
                        .font(.system(.body, weight: .semibold))
                        .foregroundStyle(tint)
                }
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)

                Spacer(minLength: 0)

                Image(systemName: isOn ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(.title3, weight: .bold))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
            }

            Text(title)
                .font(.system(.callout, weight: .bold))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            if let detail {
                Text(detail)
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(Theme.body)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            Text(status)
                .font(.system(.caption, weight: .semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(tint.opacity(0.14), in: Capsule())
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
        .sectionCard(cornerRadius: Theme.corner)
        .contentShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
