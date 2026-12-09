import AppKit
import SlotsKit
import SwiftUI

/// The palette's Comment: a plain multi-line field under the large view, always there, entered
/// with `Tab` or a click and saved as it is typed (spec 24, story 91).
///
/// It is shaded while it has the keys, and its corner says how to get in and out: `Tab` while the
/// panel has the keys, `⌘↩` while typing. The panel's key handler owns the ways in and out, so the
/// field follows `Palette.isCommentFocused` rather than deciding for itself.
struct PaletteCommentField: View {
    let palette: Palette

    @FocusState private var isFocused: Bool

    var body: some View {
        TextEditor(text: Binding(get: { palette.comment }, set: { palette.setComment($0) }))
            .font(.system(size: PaletteLayout.commentFontSize))
            .scrollContentBackground(.hidden)
            .textEditorStyle(.plain)
            .focused($isFocused)
            // An empty Slot has no Comment to write: the field stays, out of reach.
            .disabled(!palette.hasShot)
            .padding(Self.inset)
            .background {
                RoundedRectangle(cornerRadius: PaletteLayout.cardCornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(palette.isCommentFocused ? 0.10 : 0.04))
            }
            .overlay(alignment: .bottomTrailing) { hint }
            .onAppear { isFocused = palette.isCommentFocused }
            .onChange(of: palette.isCommentFocused) { _, focused in isFocused = focused }
            .onChange(of: isFocused) { _, focused in palette.setCommentFocused(focused) }
            .accessibilityLabel("Comment")
    }

    /// The room the text keeps around its lines.
    private static let inset: CGFloat = 4

    /// The ways in and out of the field, in its corner.
    private var hint: some View {
        Text(PaletteKeyRules.commentHint(isCommentFocused: palette.isCommentFocused))
            .font(.system(size: 9, design: .monospaced))
            .foregroundStyle(.tertiary)
            .padding(4)
            .allowsHitTesting(false)
    }
}
