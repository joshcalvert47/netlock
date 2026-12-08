import FamilyControls
import SwiftUI

/// Wraps `FamilyActivityPicker` in a plain header row.
///
/// The picker ships its own scrolling list, so presenting it inside a
/// `NavigationStack` stacked a translucent navigation bar on top of it — the
/// blurred band at the top of the sheet. A solid header avoids that entirely.
struct AppPickerSheet: View {
    let title: String
    let onSave: (FamilyActivitySelection) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selection: FamilyActivitySelection

    init(
        title: String,
        selection: FamilyActivitySelection,
        onSave: @escaping (FamilyActivitySelection) -> Void
    ) {
        self.title = title
        self.onSave = onSave
        _selection = State(initialValue: selection)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button("Cancel") { dismiss() }
                Spacer(minLength: 0)
                Button("Done") {
                    onSave(selection)
                    dismiss()
                }
                .fontWeight(.semibold)
            }
            .overlay {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.horizontal, 72)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(.systemBackground))

            Divider()

            FamilyActivityPicker(selection: $selection)
                .background(Color(.systemBackground))
        }
        .background(Color(.systemBackground))
    }
}
