import SlotsKit
import SwiftUI

/// The Comment: a plain multi-line field directly under the Shot, with the placeholder "Add a
/// comment" (spec 24, Comment stories 69-74).
///
/// Its height comes from `EditorLayout`, computed from the text and the width rather than
/// measured after layout, so it never goes stale. `↩` adds a line and `⌘↩` is Save: the editor's
/// key handler sees both before the field does.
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
            // The editor's key handler owns `Tab` and `Esc`, so the field follows it rather than
            // deciding for itself when it has the keys.
            .onAppear { takeKeysIfAsked() }
            .onChange(of: editor.isCommentFocused) { _, focused in isFocused = focused }
            .onChange(of: isFocused) { _, focused in editor.isCommentFocused = focused }
            .accessibilityLabel("Comment")
    }

    /// Takes the keys for the Comment when it opens focused, which is how the Preview's Comment
    /// button opens the editor.
    ///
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

    /// "Add a comment", shown while the Comment is empty. A Comment that is only whitespace
    /// counts as none (spec 24, story 74), so it shows the placeholder too.
    ///
    /// The text view keeps no room above its first line and `textLeading` to its left, so the
    /// placeholder takes exactly that and its first glyph lands on the caret's.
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
