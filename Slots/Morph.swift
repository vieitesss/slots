import SwiftUI

/// One layer's flight: where it starts, where it lands, and the corners it rounds by.
///
/// A flight is what the Morph motion in spec 24 moves: a capture flying from its rect to
/// the Preview corner, the card flying into the Menu bar icon, a Shot dropping away. The
/// editor reuses the same pair for the Preview to editor flight.
struct MorphFlight: Equatable {
    /// The layer's rect at the start of the flight and where it lands, in the stage's
    /// coordinates.
    var from: CGRect
    var to: CGRect
    /// The layer's corner radius at the start of the flight and where it lands.
    var fromRadius: CGFloat
    var toRadius: CGFloat

    /// The rect `progress` of the way along the flight, 0 being its start.
    func rect(at progress: CGFloat) -> CGRect {
        CGRect(
            x: from.minX + (to.minX - from.minX) * progress,
            y: from.minY + (to.minY - from.minY) * progress,
            width: from.width + (to.width - from.width) * progress,
            height: from.height + (to.height - from.height) * progress
        )
    }

    /// The corner radius `progress` of the way along the flight.
    func radius(at progress: CGFloat) -> CGFloat {
        fromRadius + (toRadius - fromRadius) * progress
    }
}

/// One layer of a Morph flight. As `progress` goes from 0 to 1 the layer's position, size,
/// and corner radius move together, so it travels as one shape instead of being content
/// resized inside a frame.
///
/// The layer is built per frame with the corner radius of the moment: the glass draws its
/// own shape, so its corners have to round with the flight rather than with a clip.
struct Morph<Layer: View>: View {
    /// 0 where the flight starts, 1 where it lands.
    var progress: CGFloat
    let flight: MorphFlight
    @ViewBuilder let layer: (CGFloat) -> Layer

    var body: some View {
        EmptyView().modifier(MorphGeometry(progress: progress, flight: flight, layer: layer))
    }
}

/// The animated half of `Morph`: a modifier whose animatable value is the flight's, so
/// SwiftUI steps the layer through the flight instead of cutting to where it lands.
private struct MorphGeometry<Layer: View>: ViewModifier, Animatable {
    var progress: CGFloat
    let flight: MorphFlight
    let layer: (CGFloat) -> Layer

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let radius = flight.radius(at: progress)
        let rect = flight.rect(at: progress)
        return layer(radius)
            .frame(width: rect.width, height: rect.height)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .position(x: rect.midX, y: rect.midY)
    }
}
