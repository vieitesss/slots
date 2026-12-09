import SlotsKit
import SwiftUI

/// The editor's control row: the Slot Done files into on the left, and Copy, Discard, and Done
/// on the right, shortened in three steps when it doesn't fit (spec 24, Editor).
///
/// The left side is the five Slot chips for a new Shot, with a dot on the Current Slot and the
/// chosen chip filled, or "<Slot name> · autosaves" for a saved one. The row keeps the places,
/// between the left side and Copy, for the "Re-captured" Undo chip and Re-capture, which arrive
/// with a later item.
struct ControlRow: View {
    let editor: Editor

    /// The gap between the row's items, which `EditorLayout` measures the row with.
    private static let spacing: CGFloat = 8
    /// The height of a chip or a button, inside the row's own height.
    private static let itemHeight: CGFloat = 22

    var body: some View {
        HStack(spacing: Self.spacing) {
            left
            Spacer(minLength: Self.spacing)
            right
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: .medium))
        .frame(height: EditorLayout.controlRowHeight)
    }

    private var style: EditorLayout.ControlRowStyle { editor.controlRowStyle }

    // MARK: - Left

    @ViewBuilder private var left: some View {
        if editor.isNewShot {
            ForEach(1...Library.slotCount, id: \.self) { slot in
                slotChip(slot)
            }
        } else if let label = editor.savedSlotLabel {
            Text(style == .full ? "\(label) · autosaves" : label)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// One Slot of the row: a click picks the Slot Done files into.
    private func slotChip(_ slot: Int) -> some View {
        let isCurrent = slot == editor.currentSlot
        let isChosen = slot == editor.chosenSlot
        return Button { editor.pick(slot) } label: {
            HStack(spacing: 4) {
                if isCurrent {
                    Circle()
                        .fill(isChosen ? Color.white : Color.accentColor)
                        .frame(
                            width: EditorLayout.currentDotSize,
                            height: EditorLayout.currentDotSize
                        )
                }
                if style == .full {
                    Text(editor.slotLabel(slot)).lineLimit(1)
                } else {
                    Text("\(slot)")
                }
            }
            .foregroundStyle(isChosen ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .frame(height: Self.itemHeight)
            .background(
                Capsule().fill(isChosen ? Color.accentColor : Color.primary.opacity(0.1))
            )
        }
        .help("File into \(editor.slotLabel(slot))")
    }

    // MARK: - Right

    @ViewBuilder private var right: some View {
        action("Copy", symbol: "doc.on.doc") { editor.copy() }
        if editor.isNewShot {
            action("Discard", symbol: "trash") { editor.discard() }
        }
        action("Done", symbol: "checkmark") { editor.done() }
    }

    /// One action of the row: its symbol and label, or its symbol alone at the row's last step.
    private func action(_ title: String, symbol: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                if style != .icons {
                    Text(title)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: Self.itemHeight)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.1))
            )
        }
        .help(title)
    }
}
