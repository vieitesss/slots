import SlotsKit
import SwiftUI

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

    private var divider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.15))
            .frame(width: 22, height: 1)
            .padding(.vertical, EditorLayout.toolDividerSpacing)
    }
}
