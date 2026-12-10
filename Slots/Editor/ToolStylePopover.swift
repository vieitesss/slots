import SlotsKit
import SwiftUI

struct ToolStylePopover: View {
    let editor: Editor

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
