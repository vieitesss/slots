import SlotsKit
import SwiftUI

/// The style controls the swatch's popover and the style bar share: the eight inks, the three
/// weights, and the fill or the zoom the tool has (spec 24, stories 51-55, 60).
///
/// Both surfaces arrange these same buttons their own way, so a change here is a change to both,
/// and every change is one edit that becomes its tool's remembered style (story 61).

extension Zoom {
    /// A zoom as the spec writes it: "1.5×", "2×", "3×", "4×".
    var label: String {
        self == .x1_5 ? "1.5×" : "\(Int(rawValue))×"
    }
}

/// The eight inks, with the one in use ringed.
struct InkChoices: View {
    let editor: Editor
    /// How many inks to a row: four in the popover, eight in the bar.
    var columns = 4
    var size: CGFloat = 20
    var spacing: CGFloat = 6

    var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(size), spacing: spacing), count: columns),
            spacing: spacing
        ) {
            ForEach(Ink.allCases, id: \.self) { ink in
                let isChosen = ink == editor.style.ink
                Button { editor.restyle { $0.ink = ink } } label: {
                    Circle()
                        .fill(Color(cgColor: ink.color))
                        .overlay(
                            Circle().strokeBorder(
                                Color.primary.opacity(isChosen ? 0.9 : 0.15),
                                lineWidth: isChosen ? 2 : 1
                            )
                        )
                        .frame(width: size, height: size)
                }
                .buttonStyle(.plain)
                .help(ink.rawValue.capitalized)
            }
        }
    }
}

/// The three weights: how thick the tool draws, and how big a text mark's letters start.
struct WeightChoices: View {
    let editor: Editor
    var height: CGFloat = 22
    var spacing: CGFloat = 6

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(Weight.allCases, id: \.self) { weight in
                Pill(
                    label: weight.rawValue.capitalized,
                    isChosen: weight == editor.style.weight,
                    height: height
                ) {
                    editor.restyle { $0.weight = weight }
                }
            }
        }
    }
}

/// What the tool has besides its ink: a solid fill for the shapes that can hide what is under
/// them, and the magnification for a Loupe (spec 24, stories 51-52, 55).
struct ToolOptions: View {
    let editor: Editor
    var height: CGFloat = 22
    var spacing: CGFloat = 6

    var body: some View {
        switch editor.styleTool {
        case .rectangle, .ellipse, .text:
            // A filled text mark is a coloured label behind its letters, which is what Copy draws
            // (spec 24, stories 51-53).
            Pill(label: "Fill", isChosen: editor.style.filled, height: height) {
                editor.restyle { $0.filled.toggle() }
            }
        case .loupe:
            HStack(spacing: spacing) {
                ForEach(Zoom.allCases, id: \.self) { zoom in
                    Pill(label: zoom.label, isChosen: zoom == editor.style.zoom, height: height) {
                        editor.restyle { $0.zoom = zoom }
                    }
                }
            }
        case .select, .line, .arrow, .pen, .highlighter, .crop:
            EmptyView()
        }
    }
}

/// One choice drawn as a capsule: a weight, the fill, or a loupe's magnification. It draws itself
/// at the width `EditorLayout` works the bar's own width out from, so the two agree.
struct Pill: View {
    let label: String
    let isChosen: Bool
    var height: CGFloat = 22
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(isChosen ? Color.white : Color.primary)
                .frame(width: EditorLayout.pillWidth(label), height: height)
                .background(
                    Capsule().fill(isChosen ? Color.accentColor : Color.primary.opacity(0.1))
                )
        }
        .buttonStyle(.plain)
    }
}
