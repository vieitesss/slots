import AppKit
import Observation
import SwiftUI

/// The card's last flight: Done sends the card into the Menu bar icon (spec 24, Motion:
/// File; story 138).
///
/// A window cannot shrink and move as one shape, so the card is taken as an image, its
/// window is ordered out, and the image flies on the Stage the Preview flies on. It
/// shrinks from the card's rect to the icon's, rounding its corners on the way, and fades
/// over the second half of the flight, as a filed Shot does. The window closes when the
/// flight lands.
@MainActor
@Observable
final class WelcomeCollapse {
    /// The icon's corner radius, which is what the card's corners round to.
    private static let iconCornerRadius: CGFloat = 7
    /// How long the card fades over, and how far into the flight the fade starts.
    private static let fadeDelay: Double = 0.21
    private static let fadeDuration: Double = 0.21

    private let stage: Stage
    /// The flight's claim on the stage. Another surface taking the stage ends the flight
    /// where it is: the card closes and the stage is left to its new owner.
    private let owner = Stage.Owner()
    private let card: NSWindow
    /// The card as it looked on its last frame.
    let image: NSImage
    /// From where the card is to where the icon is, in the Stage's coordinates.
    let flight: MorphFlight
    /// How far along the flight the card is: 0 where it starts, 1 in the icon.
    var progress: CGFloat = 0
    /// The card, gone by the time it lands.
    var opacity: CGFloat = 1
    /// Whether the flight is over: it landed, or another surface took the stage.
    private var isOver = false

    private init(card: NSWindow, image: NSImage, flight: MorphFlight, stage: Stage) {
        self.card = card
        self.image = image
        self.flight = flight
        self.stage = stage
        owner.onEvicted = { [weak self] in self?.land() }
    }

    /// Flies `card` into `icon`, then closes it. A card with no icon to land in, or one
    /// that cannot be drawn as an image, just closes.
    static func fly(_ card: NSWindow, into icon: NSRect?, on stage: Stage?) {
        guard let stage,
              let icon,
              let screen = card.screen ?? NSScreen.main,
              let image = snapshot(of: card)
        else {
            card.close()
            return
        }
        let collapse = WelcomeCollapse(
            card: card,
            image: image,
            flight: MorphFlight(
                from: stageRect(card.frame, on: screen),
                to: landing(icon, on: screen),
                fromRadius: WelcomeView.cornerRadius,
                toRadius: iconCornerRadius
            ),
            stage: stage
        )
        // The window goes first, so only one card is ever on screen.
        card.orderOut(nil)
        stage.present(collapse.owner, on: screen) { _ in
            AnyView(WelcomeFlightCard(collapse: collapse))
        }
        // The flight starts in the turn after the card arrives on the Stage: set together,
        // SwiftUI merges the start and the animation, and the card flies from wherever it
        // last was.
        Task { @MainActor in
            withAnimation(.easeOut(duration: fadeDuration).delay(fadeDelay)) {
                collapse.opacity = 0
            }
            withAnimation(
                .spring(response: 0.42, dampingFraction: 0.92),
                completionCriteria: .logicallyComplete
            ) {
                collapse.progress = 1
            } completion: {
                collapse.land()
            }
        }
    }

    /// What landing is: the Stage empties, and the card that flew closes. A flight another
    /// surface replaced lands where it is — its clear is a replaced owner's, so the new
    /// surface stays — and the card closes once.
    func land() {
        guard !isOver else { return }
        isOver = true
        stage.clear(owner)
        card.close()
    }

    /// The card as one image. What flies has to be a picture, because a window cannot
    /// change shape on the way.
    private static func snapshot(of card: NSWindow) -> NSImage? {
        guard let view = card.contentView,
              let representation = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else {
            return nil
        }
        view.cacheDisplay(in: view.bounds, to: representation)
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(representation)
        return image
    }

    /// Where the card lands, in the Stage's coordinates: the Menu bar icon.
    ///
    /// An icon on another screen is copied into this screen's menu bar, the way a filed
    /// Shot's is, so the card still lands in the corner it belongs in rather than off
    /// this screen.
    private static func landing(_ icon: NSRect, on screen: NSScreen) -> CGRect {
        guard let iconScreen = NSScreen.screens.first(where: {
            $0.frame.contains(CGPoint(x: icon.midX, y: icon.midY))
        }), iconScreen.displayID != screen.displayID else {
            return stageRect(icon, on: screen)
        }
        return stageRect(NSRect(
            x: screen.frame.maxX - (iconScreen.frame.maxX - icon.minX),
            y: screen.frame.maxY - (iconScreen.frame.maxY - icon.minY),
            width: icon.width,
            height: icon.height
        ), on: screen)
    }

    /// A rect in AppKit's screen space, in the Stage's coordinates: the screen's top-left
    /// corner is (0, 0) and y grows down.
    private static func stageRect(_ rect: NSRect, on screen: NSScreen) -> CGRect {
        CGRect(
            x: rect.minX - screen.frame.minX,
            y: screen.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }
}

/// The card on its way: one `Morph` layer, so its place, its size, and its corners move as
/// one shape, drawn on glass so the flight reads as the card and not as a picture of it.
struct WelcomeFlightCard: View {
    let collapse: WelcomeCollapse

    var body: some View {
        Morph(progress: collapse.progress, flight: collapse.flight) { radius in
            Image(nsImage: collapse.image)
                .resizable()
                .glassEffect(
                    .regular,
                    in: RoundedRectangle(cornerRadius: radius, style: .continuous)
                )
        }
        .opacity(collapse.opacity)
        // A card on its way is not something to click.
        .allowsHitTesting(false)
    }
}
