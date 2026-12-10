import SlotsKit
import SwiftUI

extension Zoom {
    var label: String {
        self == .x1_5 ? "1.5×" : "\(Int(rawValue))×"
    }
}

struct InkChoices: View {
    let editor: Editor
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

struct ToolOptions: View {
    let editor: Editor
    var height: CGFloat = 22
    var spacing: CGFloat = 6

    var body: some View {
        switch editor.styleTool {
        case .rectangle, .ellipse, .text:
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
