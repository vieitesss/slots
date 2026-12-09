import SlotsKit

/// The tool column's tools, with the key each one answers to (spec 24, stories 46-47).
enum MarkupTool: CaseIterable {
    /// Picks existing marks; draws nothing itself.
    case select
    case rectangle
    case ellipse
    case line
    case arrow
    case text
    case pen
    case highlighter
    case loupe
    /// Crop is its own mode: the tool column keeps its place under a divider.
    case crop

    /// The tools that draw a mark, in the column's order between Select and the colour swatch.
    static let drawing: [MarkupTool] = [
        .rectangle, .ellipse, .line, .arrow, .text, .pen, .highlighter, .loupe,
    ]

    /// The column's order: Select, the eight drawing tools, then the swatch, a divider, and Crop.
    static let column: [MarkupTool] = [.select] + drawing

    /// Whether the tool draws a mark. A drawing tool draws one and goes back to Select
    /// (spec 24, story 48).
    var isDrawing: Bool { Self.drawing.contains(self) }

    /// The left-hand key that picks the tool: `V R E S A T D F Z`, and `C` for Crop.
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

    /// The tool `key` picks, in either case: the keys are unshifted letters.
    static func tool(for key: Character) -> MarkupTool? {
        let key = Character(key.lowercased())
        return allCases.first { $0.key == key }
    }

    /// The symbol the column shows the tool with.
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

    /// The tool's name, for its help tag.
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

    /// The style a tool's marks draw with until the swatch changes it: the highlighter starts
    /// yellow, and every other tool starts in the model's default ink (spec 24, story 54).
    var defaultStyle: Mark.Style {
        self == .highlighter ? Mark.Style(ink: .yellow) : Mark.Style()
    }

    /// What every drawing tool draws with before any style is chosen.
    static var defaultStyles: [MarkupTool: Mark.Style] {
        Dictionary(uniqueKeysWithValues: drawing.map { ($0, $0.defaultStyle) })
    }

    /// The tool that draws a mark of `kind`, which is what a mark's style belongs to.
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
