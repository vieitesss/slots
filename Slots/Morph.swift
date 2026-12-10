import SwiftUI

struct MorphFlight: Equatable {
    var from: CGRect
    var to: CGRect
    var fromRadius: CGFloat
    var toRadius: CGFloat

    func rect(at progress: CGFloat) -> CGRect {
        CGRect(
            x: from.minX + (to.minX - from.minX) * progress,
            y: from.minY + (to.minY - from.minY) * progress,
            width: from.width + (to.width - from.width) * progress,
            height: from.height + (to.height - from.height) * progress
        )
    }

    func radius(at progress: CGFloat) -> CGFloat {
        fromRadius + (toRadius - fromRadius) * progress
    }
}

struct Morph<Layer: View>: View {
    var progress: CGFloat
    let flight: MorphFlight
    @ViewBuilder let layer: (CGFloat) -> Layer

    var body: some View {
        EmptyView().modifier(MorphGeometry(progress: progress, flight: flight, layer: layer))
    }
}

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
