import SlotsKit
import SwiftUI

/// The editor's tool column: Select, the eight drawing tools, the colour swatch, and Crop under
/// a divider (spec 24, story 46).
///
/// A drawing tool draws one mark and goes back to Select; pressed again it locks on, and shows a
/// lock glyph while it stays (stories 48-49). The swatch opens the same options the style bar
/// holds, for the selected mark or for the tool's next mark (story 60).
struct ToolColumn: View {
    let editor: Editor

    @State private var isSwatchOpen = false

    var body: some View {
        VStack(spacing: EditorLayout.toolButtonSpacing) {
            ForEach(MarkupTool.column, id: \.self) { tool in
                button(tool)
            }
            swatch
            divider
            button(.crop)
        }
        .padding(.vertical, EditorLayout.toolColumnPadding)
        .frame(maxWidth: .infinity)
    }

    /// One tool of the column: its symbol, filled while it is the tool that draws, with the lock
    /// glyph once it has locked on.
    private func button(_ tool: MarkupTool) -> some View {
        let isActive = editor.tool == tool
        return Button { editor.pick(tool) } label: {
            Image(systemName: tool.symbol)
                .font(.system(size: 13))
                .foregroundStyle(isActive ? Color.white : Color.primary)
                .frame(width: EditorLayout.toolButtonSize, height: EditorLayout.toolButtonSize)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isActive ? Color.accentColor : Color.clear)
                )
                .overlay(alignment: .bottomTrailing) {
                    if isActive, editor.isToolLocked, tool.isDrawing {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(3)
                    }
                }
        }
        .buttonStyle(.plain)
        .help("\(tool.name) (\(String(tool.key).uppercased()))")
    }

    /// The colour swatch: a dot in the ink being drawn with, which opens the inks, the weights,
    /// and the tool's own options (spec 24, story 60).
    private var swatch: some View {
        Button { isSwatchOpen.toggle() } label: {
            Circle()
                .fill(Color(cgColor: editor.style.ink.color))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1))
                .frame(width: 16, height: 16)
                .frame(width: EditorLayout.toolButtonSize, height: EditorLayout.toolButtonSize)
        }
        .buttonStyle(.plain)
        .help("Colour and weight")
        .popover(isPresented: $isSwatchOpen, arrowEdge: .trailing) {
            ToolStylePopover(editor: editor)
        }
    }

    /// The divider between the drawing tools and Crop.
    private var divider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.15))
            .frame(width: 22, height: 1)
            .padding(.vertical, EditorLayout.toolDividerSpacing)
    }
}
