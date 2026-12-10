import SlotsKit

enum MarkupTool: CaseIterable {
    case select
    case rectangle
    case ellipse
    case line
    case arrow
    case text
    case pen
    case highlighter
    case loupe
    case crop

    static let drawing: [MarkupTool] = [
        .rectangle, .ellipse, .line, .arrow, .text, .pen, .highlighter, .loupe,
    ]

    static let column: [MarkupTool] = [.select] + drawing

    var isDrawing: Bool { Self.drawing.contains(self) }

    var key: Character {
        switch self {
        case .select: "v"
        case .rectangle: "r"
        case .ellipse: "e"
        case .line: "s"
        case .arrow: "a"
        case .text: "t"
        case .pen: "d"
        case .highlighter: "f"
        case .loupe: "z"
        case .crop: "c"
        }
    }

    static func tool(for key: Character) -> MarkupTool? {
        let key = Character(key.lowercased())
        return allCases.first { $0.key == key }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .text: "textformat"
        case .pen: "pencil.tip"
        case .highlighter: "highlighter"
        case .loupe: "magnifyingglass"
        case .crop: "crop"
        }
    }

    var name: String {
        switch self {
        case .select: "Select"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .line: "Line"
        case .arrow: "Arrow"
        case .text: "Text"
        case .pen: "Pen"
        case .highlighter: "Highlighter"
        case .loupe: "Loupe"
        case .crop: "Crop"
        }
    }

    var defaultStyle: Mark.Style {
        self == .highlighter ? Mark.Style(ink: .yellow) : Mark.Style()
    }

    static var defaultStyles: [MarkupTool: Mark.Style] {
        Dictionary(uniqueKeysWithValues: drawing.map { ($0, $0.defaultStyle) })
    }

    static func tool(for kind: Mark.Kind) -> MarkupTool {
        switch kind {
        case .rect: .rectangle
        case .ellipse: .ellipse
        case .line: .line
        case .arrow: .arrow
        case .text: .text
        case .pen: .pen
        case .highlighter: .highlighter
        case .loupe: .loupe
        }
    }
}
