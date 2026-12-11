import SlotsKit
import SwiftUI

struct ControlRow: View {
    let editor: Editor

    private static let spacing: CGFloat = 8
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

    @ViewBuilder private var left: some View {
        if editor.isCropping {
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
        .slotNameHint(editor.slotLabel(slot), showsHint: style != .full)
    }

    @ViewBuilder private var right: some View {
        if editor.isCropping {
            action("Cancel", symbol: "xmark") { editor.cancelCrop() }
            action("Apply", symbol: "checkmark") { editor.applyCrop() }
        } else {
            qrAction
            if editor.isRecaptured {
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

    /// One code is a button that says what it does; several are a menu that lists them all.
    @ViewBuilder private var qrAction: some View {
        if let title = EditorLayout.qrActionTitle(editor.qr) {
            if editor.qr.count == 1, let payload = editor.qr.first {
                action(title, symbol: payload.systemImage) { editor.useQR(payload) }
            } else {
                Menu {
                    ForEach(editor.qr, id: \.decoded) { payload in
                        Button(payload.decoded) { editor.useQR(payload) }
                    }
                } label: {
                    actionLabel(title, symbol: "qrcode")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Open or copy a QR code in this Shot")
                .accessibilityLabel("QR")
            }
        }
    }

    private var undoLabel: String {
        style == .full ? "Undo Re-captured" : "Undo"
    }

    private func action(_ title: String, symbol: String, run: @escaping () -> Void) -> some View {
        Button(action: run) { actionLabel(title, symbol: symbol) }
            .help(title)
    }

    /// The row's look, shared by its buttons and the menu that stands in for one.
    private func actionLabel(_ title: String, symbol: String) -> some View {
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
}
