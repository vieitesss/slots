import CoreGraphics

extension Ink {
    /// The opaque colour an ink draws in, in sRGB.
    public var color: CGColor {
        let (red, green, blue) = rgb
        return CGColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }

    /// The colour a filled text label's letters are drawn in, so they stay readable.
    var contrastColor: CGColor {
        self == .yellow || self == .white
            ? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
            : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    }

    private var rgb: (CGFloat, CGFloat, CGFloat) {
        switch self {
        case .red: (1.00, 0.23, 0.19)
        case .orange: (1.00, 0.58, 0.00)
        case .yellow: (1.00, 0.80, 0.00)
        case .green: (0.20, 0.78, 0.35)
        case .blue: (0.00, 0.48, 1.00)
        case .purple: (0.69, 0.32, 0.87)
        case .black: (0.00, 0.00, 0.00)
        case .white: (1.00, 1.00, 1.00)
        }
    }
}

extension Weight {
    /// How thick a stroke is drawn, in image points.
    var strokeWidth: CGFloat {
        switch self {
        case .thin: 2
        case .medium: 4
        case .thick: 8
        }
    }

    /// The highlighter is wide whatever the weight.
    var highlighterWidth: CGFloat {
        switch self {
        case .thin: 12
        case .medium: 20
        case .thick: 32
        }
    }
}
