import SlotsKit
import SwiftUI

struct CommentField: View {
    let editor: Editor
    /// How far the text view keeps its text from the field's leading edge: its text container's
    /// line fragment padding, which is all of it, since the container sits at the view's corner.
    /// The placeholder takes the same room, so it starts where typed text and the caret do.
    private static let textLeading: CGFloat = 5

    @FocusState private var isFocused: Bool

    var body: some View {
        TextEditor(text: Binding(get: { editor.comment }, set: { editor.setComment($0) }))
            .font(.system(size: EditorLayout.commentFontSize))
            .scrollContentBackground(.hidden)
            .textEditorStyle(.plain)
            .focused($isFocused)
            .overlay(alignment: .topLeading) { placeholder }
            .onAppear { takeKeysIfAsked() }
            .onChange(of: editor.isCommentFocused) { _, focused in isFocused = focused }
            .onChange(of: isFocused) { _, focused in editor.isCommentFocused = focused }
            .accessibilityLabel("Comment")
    }

    /// A focus set as the field appears is dropped: the field's text view is not in the window's
    /// responder chain yet, so the panel keeps the keys and typing goes nowhere. One set on the
    /// next turn lands on the field, and the caret with it.
    private func takeKeysIfAsked() {
        guard editor.isCommentFocused else { return }
        Task { @MainActor in
            guard editor.isCommentFocused else { return }
            isFocused = true
        }
    }

    private var placeholder: some View {
        Text("Add a comment")
            .font(.system(size: EditorLayout.commentFontSize))
            .foregroundStyle(.tertiary)
            .padding(.leading, Self.textLeading)
            .allowsHitTesting(false)
            .opacity(
                editor.comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 1 : 0
            )
    }
}
