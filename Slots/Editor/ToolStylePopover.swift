import SlotsKit
import SwiftUI

/// The colour swatch's popover: the eight inks, the three weights, and the fill or the zoom the
/// active tool has (spec 24, stories 51-55, 60).
///
/// It holds the same controls the style bar does. It changes what the selected mark is drawn
/// with, and what its tool draws next; with nothing selected it sets the next mark's style alone.
struct ToolStylePopover: View {
    let editor: Editor

    /// The popover's width: four inks to a row, and the weight and option pills below them.
    private static let width: CGFloat = 172
    private static let spacing: CGFloat = 6
    private static let pillHeight: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            InkChoices(editor: editor, columns: 4, size: 20, spacing: Self.spacing)
            WeightChoices(editor: editor, height: Self.pillHeight, spacing: Self.spacing)
            ToolOptions(editor: editor, height: Self.pillHeight, spacing: Self.spacing)
        }
        .frame(width: Self.width, alignment: .leading)
        .padding(12)
    }
}
