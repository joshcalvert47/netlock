import SwiftUI

// MARK: - Scaffold

/// The bar every tab wears: the same icon tile, the same type sizes and the same
/// refresh control, pinned above the scroll view so it never moves on scroll.
struct TopBar: View {
    @Environment(ProtectionModel.self) private var model

    let symbol: String
    let title: String
    var subtitle: String?
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.14))
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                    .symbolEffect(.bounce, value: title)
            }
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title2.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
        .background(Color(.systemGroupedBackground))
    }
}

/// The look the setup wizard uses, shared with every tab: the pinned top bar and
/// a column of cards on the grouped background, instead of a stock settings list.
struct ScreenScaffold<Content: View>: View {
    let symbol: String
    let title: String
    let subtitle: String
    var tint: Color = .accentColor
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            TopBar(symbol: symbol, title: title, subtitle: subtitle, tint: tint)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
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
        .background(Color(.systemGroupedBackground))
        .toolbar(.hidden, for: .navigationBar)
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
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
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
                .font(.headline)
                .padding(.horizontal, 4)

            Card {
                content
            }

            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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
    var tint: Color = .accentColor
    let title: String
    var value: String?
    /// Green for on, red for off, secondary for a neutral count.
    var valueTint: Color = .secondary
    var showsChevron = true

    var body: some View {
        HStack(spacing: 12) {
            SymbolTile(symbol: symbol, tint: tint)
            Text(title)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .foregroundStyle(valueTint)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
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
    var tint: Color = .accentColor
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
                        .font(.subheadline.weight(.semibold))
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .tint(.accentColor)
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
                .font(.headline)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// A small tinted capsule that labels the state of a card at a glance.
struct StatusBadge: View {
    let text: String
    var tint: Color = .green

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.13), in: Capsule())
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
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                }
            }
            .frame(width: 40, height: 40)
            .background(Color(.secondarySystemGroupedBackground), in: Circle())
            .overlay {
                Circle()
                    .strokeBorder(.primary.opacity(0.06), lineWidth: 1)
            }
        }
        .buttonStyle(PressableStyle())
        .tint(.primary)
    }
}

/// A half-width card: bold title, tinted glyph in the corner, a short status
/// line and a capsule reading the state, so six controls scan as a grid.
struct LayerTile: View {
    let symbol: String
    let title: String
    let detail: String
    let status: String
    let isOn: Bool

    private var tint: Color { isOn ? .green : .red }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }

            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            Text(status)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(Color(.tertiarySystemFill), in: Capsule())
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
