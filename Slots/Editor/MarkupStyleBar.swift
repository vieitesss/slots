import SlotsKit
import SwiftUI

struct MarkupStyleBar: View {
    let editor: Editor

    var body: some View {
        let size = EditorLayout.styleBarSize(for: editor.styleTool)
        VStack(spacing: EditorLayout.styleBarSpacing) {
            HStack(spacing: EditorLayout.styleBarSpacing) {
                InkChoices(
                    editor: editor,
                    columns: Ink.allCases.count,
                    size: EditorLayout.styleBarInkSize,
                    spacing: EditorLayout.styleBarSpacing
                )
                Spacer(minLength: 0)
            }
            HStack(spacing: EditorLayout.styleBarSpacing) {
                WeightChoices(
                    editor: editor,
                    height: EditorLayout.styleBarPillHeight,
                    spacing: EditorLayout.styleBarSpacing
                )
                Spacer(minLength: 0)
                ToolOptions(
                    editor: editor,
                    height: EditorLayout.styleBarPillHeight,
                    spacing: EditorLayout.styleBarSpacing
                )
                delete
            }
        }
        .padding(EditorLayout.styleBarPadding)
        .frame(width: size.width, height: size.height, alignment: .leading)
        .glassEffect(
            .regular,
            in: RoundedRectangle(cornerRadius: EditorLayout.styleBarCornerRadius, style: .continuous)
        )
    }

    private var delete: some View {
        Button { _ = editor.deleteSelectedMark() } label: {
            Image(systemName: "trash")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.red)
                .frame(
                    width: EditorLayout.styleBarDeleteWidth,
                    height: EditorLayout.styleBarPillHeight
                )
                .background(Capsule().fill(Color.primary.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .help("Delete")
    }
}
