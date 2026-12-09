import SlotsKit
import SwiftUI

/// The colour swatch's popover: the eight inks, the three weights, and the fill or the zoom the
/// active tool has (spec 24, stories 51-55, 60).
///
/// It changes what the selected mark is drawn with, and what its tool draws next; with nothing
/// selected it sets the next mark's style alone.
struct ToolStylePopover: View {
    let editor: Editor

    /// The popover's width: four inks to a row, and the row of weights below them.
    private static let width: CGFloat = 172
    private static let inkSize: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            inks
            weights
            options
        }
        .frame(width: Self.width, alignment: .leading)
        .padding(12)
    }

    /// The eight inks, two rows of four, with the one in use ringed.
    private var inks: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(Self.inkSize), spacing: 6), count: 4),
            spacing: 6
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
                        .frame(width: Self.inkSize, height: Self.inkSize)
                }
                .buttonStyle(.plain)
                .help(ink.rawValue.capitalized)
            }
        }
    }

    /// The three weights: how thick the tool draws, and how big a text mark's letters start.
    private var weights: some View {
        HStack(spacing: 6) {
            ForEach(Weight.allCases, id: \.self) { weight in
                let isChosen = weight == editor.style.weight
                Button { editor.restyle { $0.weight = weight } } label: {
                    Text(weight.rawValue.capitalized)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isChosen ? Color.white : Color.primary)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(
                            Capsule().fill(isChosen ? Color.accentColor : Color.primary.opacity(0.1))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// What the tool has besides its ink: a solid fill for the shapes that can hide what is under
    /// them, and the magnification for a Loupe (spec 24, stories 51-52, 55).
    @ViewBuilder private var options: some View {
        switch editor.styleTool {
        case .rectangle, .ellipse:
            Toggle(
                "Fill",
                isOn: Binding(
                    get: { editor.style.filled },
                    set: { filled in editor.restyle { $0.filled = filled } }
                )
            )
            .toggleStyle(.switch)
            .font(.system(size: 11, weight: .medium))
        case .loupe:
            HStack(spacing: 6) {
                ForEach(Zoom.allCases, id: \.self) { zoom in
                    let isChosen = zoom == editor.style.zoom
                    Button { editor.restyle { $0.zoom = zoom } } label: {
                        Text(Self.label(for: zoom))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(isChosen ? Color.white : Color.primary)
                            .padding(.horizontal, 6)
                            .frame(height: 22)
                            .background(
                                Capsule().fill(
                                    isChosen ? Color.accentColor : Color.primary.opacity(0.1)
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        default:
            EmptyView()
        }
    }

    /// A zoom as the spec writes it: "1.5×", "2×", "3×", "4×".
    private static func label(for zoom: Zoom) -> String {
        zoom == .x1_5 ? "1.5×" : "\(Int(zoom.rawValue))×"
    }
}
