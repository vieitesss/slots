import AppKit
import SlotsKit
import SwiftUI

/// The text mark being typed in place: a plain field over the canvas, where the mark's box is, in
/// the mark's own ink and size, over its coloured label when it is filled (spec 24, stories 53,
/// 59).
///
/// The canvas leaves the mark out while the field is open, so the letters and the caret are the
/// field's and sit where the mark does. `↩` and `Esc` finish the typing, and they are the
/// editor's keys, so the field only types.
struct MarkupTextView: View {
    let editor: Editor
    /// The mark as it stands, which carries its ink and whether it is filled.
    let mark: Mark

    @FocusState private var isFocused: Bool

    var body: some View {
        if let rect = editor.textEditRect {
            field(rect, style: mark.style)
        }
    }

    private func field(_ rect: CGRect, style: Mark.Style) -> some View {
        // The label is the mark's whole box and the letters sit in its top row, which is where
        // `MarkupDrawing` draws them: the box carries the label's room on every side, and only
        // the room on the left and below is slack, so the letters must not be centred in it.
        ZStack(alignment: .topLeading) {
            label(style)
            TextField("", text: Binding(get: { text(of: mark) }, set: { editor.setText($0) }))
                .textFieldStyle(.plain)
                .font(.system(size: editor.textEditFontSize))
                .foregroundStyle(letter(style))
                .padding(.leading, editor.textEditInset)
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .position(x: rect.midX, y: rect.midY)
        .focused($isFocused)
        // The field takes the keys as soon as it is there: a click with the Text tool is
        // typing (spec 24, story 53).
        .onAppear { isFocused = true }
        // The Comment taking the keys, or the sheet leaving, ends the typing where it stands.
        .onChange(of: isFocused) { _, focused in
            if !focused {
                editor.finishText()
            }
        }
        .accessibilityLabel("Text")
    }

    /// The letters a filled label draws over its ink: the renderer's contrast rule, which is not
    /// public, so it is repeated here with a black or white that matches it.
    private func letter(_ style: Mark.Style) -> Color {
        guard style.filled else { return Color(cgColor: style.ink.color) }
        return style.ink == .yellow || style.ink == .white ? .black : .white
    }

    /// The coloured label behind the letters, which is what a filled text mark copies as
    /// (spec 24, story 53).
    @ViewBuilder private func label(_ style: Mark.Style) -> some View {
        if style.filled {
            RoundedRectangle(cornerRadius: editor.textEditCornerRadius, style: .continuous)
                .fill(Color(cgColor: style.ink.color))
        }
    }

    /// What the mark says so far, which is what the field edits.
    private func text(of mark: Mark) -> String {
        guard case .text(let text, _, _) = mark.kind else { return "" }
        return text
    }
}
