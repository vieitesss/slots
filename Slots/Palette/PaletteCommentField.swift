import AppKit
import SlotsKit
import SwiftUI

struct PaletteCommentField: View {
    let palette: Palette

    @FocusState private var isFocused: Bool

    var body: some View {
        TextEditor(text: Binding(get: { palette.comment }, set: { palette.setComment($0) }))
            .font(.system(size: PaletteLayout.commentFontSize))
            .scrollContentBackground(.hidden)
            .textEditorStyle(.plain)
            .focused($isFocused)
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

    private static let inset: CGFloat = 4

    private var hint: some View {
        Text(PaletteKeyRules.commentHint(isCommentFocused: palette.isCommentFocused))
            .font(.system(size: 9, design: .monospaced))
            .foregroundStyle(.tertiary)
            .padding(4)
            .allowsHitTesting(false)
    }
}
