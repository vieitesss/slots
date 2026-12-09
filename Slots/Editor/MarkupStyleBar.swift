import SlotsKit
import SwiftUI

/// The style bar: glass floating above the selected mark with its inks, its weights, its fill or
/// zoom, and Delete (spec 24, story 60).
///
/// It holds the same controls the swatch's popover does. Changing one restyles the mark and
/// becomes its tool's remembered style, as one edit; Delete removes the mark, as one edit.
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

    /// Delete: removes the selected mark, as one edit (spec 24, story 58).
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
