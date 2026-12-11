import SwiftUI

/// Shows a Slot's name beside its chip once the pointer rests on the chip, and names the chip
/// "File into <name>" for VoiceOver.
///
/// The hint takes no part in the row's layout: the chip keeps its number and its size, the hint is
/// drawn over the stage, and it takes no hits, so the pointer keeps talking to the chip underneath.
/// It appears far sooner than the system's `.help` tooltip, and leaves at once so a stale name
/// never sits under the pointer.
struct SlotNameHint: ViewModifier {
    /// Which side of the chip the hint hangs on.
    enum Placement {
        /// Above the chip's leading edge, over whatever sits behind the chip. The default.
        case above
        /// Below the chip's leading edge, with an arrow back up at it, so the hint covers no chip.
        case below

        /// How the overlay lines the hint up with the chip, before the guide below moves it clear.
        var alignment: Alignment { self == .below ? .bottomLeading : .topLeading }

        /// The room the callout keeps above its box for the arrow back at the chip.
        var arrowHeight: CGFloat { self == .below ? SlotNameHint.arrow.height : 0 }
    }

    let name: String
    /// False for a chip that shows the whole name already, where the hint would repeat it.
    let showsHint: Bool
    let placement: Placement

    @State private var isHinted = false
    @State private var rest: Task<Void, Never>?

    /// Long enough that crossing a chip does not flash its name, short enough to feel immediate.
    private static let restDelay: Duration = .milliseconds(300)
    private static let maximumWidth: CGFloat = 220
    /// Read from the alignment guide, whose closure runs off the main actor.
    private nonisolated static let gap: CGFloat = 6
    private static let cornerRadius: CGFloat = 6
    /// A pointing callout's arrow: narrow enough to read as a pointer, tall enough that the box
    /// below it starts clear of the gap and so hangs under the card's bottom edge, not over it.
    /// Read from `Placement`, which is not main actor-isolated.
    private nonisolated static let arrow = CGSize(width: 12, height: 10)

    func body(content: Content) -> some View {
        content
            .overlay(alignment: placement.alignment) {
                if isHinted {
                    hint
                }
            }
            .onHover { resting in settle(resting) }
            .onDisappear { rest?.cancel() }
            .accessibilityLabel("File into \(name)")
    }

    @ViewBuilder
    private var hint: some View {
        switch placement {
        case .above:
            callout.alignmentGuide(.top) { $0[.bottom] + Self.gap }
        case .below:
            callout.alignmentGuide(.bottom) { $0[.top] - Self.gap }
        }
    }

    /// Holds a small name up to a sensible width, and ellipsises the tail of one that is longer.
    private var callout: some View {
        Text(name)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .padding(.top, placement.arrowHeight)
            .glassEffect(.regular, in: glass)
            // A chip proposes its own small width to its overlay; `fixedSize` is what lets the
            // hint take the width it needs, up to `maximumWidth`, where the text truncates.
            .frame(maxWidth: Self.maximumWidth, alignment: .leading)
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var glass: AnyShape {
        switch placement {
        case .above:
            AnyShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        case .below:
            AnyShape(PointingBox(arrow: Self.arrow, cornerRadius: Self.cornerRadius))
        }
    }

    /// A rounded box with an arrow rising from its top edge, so the callout reads as hanging from
    /// the chip above it rather than floating under the card. The arrow sits in the hint's top
    /// padding, and starts clear of the box's leading corner so its base meets the straight edge.
    private struct PointingBox: Shape {
        let arrow: CGSize
        let cornerRadius: CGFloat

        func path(in rect: CGRect) -> Path {
            let top = rect.minY + arrow.height
            var path = Path(
                roundedRect: CGRect(
                    x: rect.minX,
                    y: top,
                    width: rect.width,
                    height: max(0, rect.height - arrow.height)
                ),
                cornerRadius: cornerRadius
            )
            let leading = rect.minX + cornerRadius + arrow.width / 2
            path.move(to: CGPoint(x: leading - arrow.width / 2, y: top))
            path.addLine(to: CGPoint(x: leading, y: rect.minY))
            path.addLine(to: CGPoint(x: leading + arrow.width / 2, y: top))
            path.closeSubpath()
            return path
        }
    }

    private func settle(_ resting: Bool) {
        rest?.cancel()
        rest = nil
        guard resting, showsHint else {
            isHinted = false
            return
        }
        rest = Task { @MainActor in
            try? await Task.sleep(for: Self.restDelay)
            guard !Task.isCancelled else { return }
            isHinted = true
        }
    }
}

extension View {
    /// Makes a Slot's chip name itself "File into <name>" for VoiceOver and show that name beside
    /// itself once the pointer rests on it.
    func slotNameHint(
        _ name: String,
        showsHint: Bool = true,
        placement: SlotNameHint.Placement = .above
    ) -> some View {
        modifier(SlotNameHint(name: name, showsHint: showsHint, placement: placement))
    }
}
