import SlotsKit
import SwiftUI

/// The editor's control row: the Slot Save files into on the left, and the "Re-captured" Undo
/// chip, then Copy + Discard, Copy + Save, Discard, and Save for a new Shot, or Re-capture,
/// Copy + Save, and Save for a saved one, shortened in three steps when it doesn't fit (spec 24,
/// Editor).
///
/// The left side is the five Slot chips for a new Shot, with a dot on the Current Slot and the
/// chosen chip filled, or "<Slot name> · autosaves" for a saved one.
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
        if editor.isCropping {
            // The crop's row is Reset, Cancel, Apply, with Reset on the row's left: resetting is not
            // a way out of the mode (spec 24, story 68).
            action("Reset", symbol: "arrow.counterclockwise") { editor.resetCrop() }
        } else if editor.isNewShot {
            ForEach(1...Library.slotCount, id: \.self) { slot in
                slotChip(slot)
            }
        } else if let label = editor.savedSlotLabel {
            Text(style == .full ? "\(label) · autosaves" : label)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// One Slot of the row: a click picks the Slot Save files into.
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
        if editor.isCropping {
            action("Cancel", symbol: "xmark") { editor.cancelCrop() }
            action("Apply", symbol: "checkmark") { editor.applyCrop() }
        } else {
            if editor.isRecaptured {
                // The Undo chip: one click undoes the Re-capture itself (spec 24, story 79).
                action(undoLabel, symbol: "arrow.uturn.backward") { editor.undo() }
            }
            if editor.isNewShot {
                action("Copy + Discard", symbol: "arrow.up.doc") { editor.copyAndDiscard() }
                action("Copy + Save", symbol: "arrow.down.doc") { editor.copyAndDone() }
                action("Discard", symbol: "trash") { editor.discard() }
            } else {
                action("Re-capture", symbol: "camera") { editor.recapture() }
                action("Copy + Save", symbol: "arrow.down.doc") { editor.copyAndDone() }
            }
            action("Save", symbol: "square.and.arrow.down") { editor.done() }
        }
    }

    /// The Undo chip's label: "Undo Re-captured" while the row has its room, "Undo" once it
    /// shortens, and its symbol alone at the row's last step (spec 24, Editor).
    private var undoLabel: String {
        style == .full ? "Undo Re-captured" : "Undo"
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
