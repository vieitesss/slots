import AppKit
import SlotsKit
import SwiftUI

struct MarkupTextView: View {
    let editor: Editor
    let mark: Mark

    @FocusState private var isFocused: Bool

    var body: some View {
        if let rect = editor.textEditRect {
            field(rect, style: mark.style)
        }
    }

    private func field(_ rect: CGRect, style: Mark.Style) -> some View {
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
        .onAppear { isFocused = true }
        .onChange(of: isFocused) { _, focused in
            if !focused {
                editor.finishText()
            }
        }
        .accessibilityLabel("Text")
    }

    private func letter(_ style: Mark.Style) -> Color {
        guard style.filled else { return Color(cgColor: style.ink.color) }
        return style.ink == .yellow || style.ink == .white ? .black : .white
    }

    @ViewBuilder private func label(_ style: Mark.Style) -> some View {
        if style.filled {
            RoundedRectangle(cornerRadius: editor.textEditCornerRadius, style: .continuous)
                .fill(Color(cgColor: style.ink.color))
        }
    }

    private func text(of mark: Mark) -> String {
        guard case .text(let text, _, _) = mark.kind else { return "" }
        return text
    }
}
