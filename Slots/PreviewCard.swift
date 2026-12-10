import AppKit
import SlotsKit
import SwiftUI

/// The Preview's card: the captured Shot, the countdown to filing, and the actions that
/// file, comment on, copy, or discard it.
///
/// It draws on the stage of the screen the Shot came from, as three surfaces: the glass,
/// the Shot, and the panes. Each one has its own resting place, and the flights move them
/// (spec 24, Motion) with the glass travelling with the Shot, so the card reads as the
/// captured rect changing shape rather than as a new window appearing.
struct PreviewCard: View {
    let preview: Preview
    let screen: NSScreen

    /// The card's size in points, which is also the region the Preview takes the mouse
    /// over: the two have to agree, so both read it here.
    static let size = CGSize(width: 320, height: 256)
    /// The image area's size; the rest of the card is the bar and the actions.
    static let imageSize = CGSize(width: 300, height: 189)
    /// How far the card sits from the screen's visible top-right corner.
    static let margin: CGFloat = 16
    /// The card's corner radius, and the Shot's inside it.
    static let cornerRadius: CGFloat = 15
    static let shotCornerRadius: CGFloat = 10

    /// The card's padding, the gap between its rows, and the height of the bar and the
    /// actions, which is what places them on the card.
    private static let padding: CGFloat = 10
    private static let spacing: CGFloat = 8
    private static let countdownHeight: CGFloat = 3
    private static let actionsHeight: CGFloat = 28
    /// How far a discarded Shot drops, and how much it shrinks on the way.
    private static let drop: CGFloat = 40
    private static let discardScale: CGFloat = 0.8
    /// The Menu bar icon's corner radius, and the size of the placeholder rect used when
    /// the icon has not been laid out yet.
    private static let iconCornerRadius: CGFloat = 7
    private static let iconSize = CGSize(width: 22, height: 22)

    /// The space between the screen's top edge and the card.
    static func topInset(on screen: NSScreen) -> CGFloat {
        screen.frame.maxY - screen.visibleFrame.maxY + margin
    }

    /// The space between the screen's right edge and the card; the Dock may sit there.
    static func trailingInset(on screen: NSScreen) -> CGFloat {
        screen.frame.maxX - screen.visibleFrame.maxX + margin
    }

    var body: some View {
        ZStack {
            Color.clear
            glass
            shot
            panes
        }
        .frame(width: screen.frame.width, height: screen.frame.height)
    }

    // MARK: - Surfaces

    /// The glass the Shot sits on. It fades in around the Shot as it arrives, travels with
    /// it, and shrinks into the Menu bar icon when the Shot is filed.
    private var glass: some View {
        Morph(progress: preview.morph, flight: glassFlight) { radius in
            Color.clear
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .contentShape(Rectangle())
        }
        .opacity(preview.glassOpacity)
        // A click anywhere on the card that is not one of its buttons opens the editor, as a
        // click on the Shot does (spec 24, story 19).
        .onTapGesture { preview.openEditor() }
        // Hovering pauses the countdown. The Preview answers "is the pointer on the card"
        // from its frame: entering is its poll's business, and leaving is asked for here at
        // once instead of waiting a tick. The exit is a question, not an answer, because the
        // action row sits above the glass as a sibling: moving onto a Slot, Copy or Discard
        // is an exit from the glass and not from the card (issue #28).
        .onHover { isHovering in
            if !isHovering {
                preview.pollPointer()
            }
        }
    }

    /// The Shot itself: one view from the rect it was captured in, to the card, and out
    /// to the Menu bar icon.
    private var shot: some View {
        Morph(progress: preview.morph, flight: shotFlight) { _ in
            image
        }
        .opacity(preview.shotOpacity)
    }

    /// A click opens the editor and stops the countdown for good; a drag hands the Shot
    /// to another app.
    private var image: some View {
        Group {
            if let captured = preview.image {
                Image(decorative: captured, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Rectangle().fill(Color.primary.opacity(0.08))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { preview.openEditor() }
        .onDrag { preview.dragOut() ?? NSItemProvider() }
        .help("Open the editor")
    }

    /// The countdown and the actions: they fade in once the card has landed and out again
    /// before a filed Shot leaves.
    private var panes: some View {
        VStack(spacing: Self.spacing) {
            countdown
            actions
        }
        .frame(width: Self.imageSize.width, height: panesFrame.height)
        .position(x: panesFrame.midX, y: panesFrame.midY)
        .opacity(preview.panesOpacity)
    }

    private var countdown: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: proxy.size.width * preview.progress)
            }
        }
        .frame(height: Self.countdownHeight)
        // The bar is drawn, not touched: a click on it is a click on the card, and opens the
        // editor like every other part of it (spec 24, story 19).
        .allowsHitTesting(false)
        .accessibilityLabel("Time left before the Shot is filed")
    }

    private var actions: some View {
        HStack(spacing: 6) {
            ForEach(1...Library.slotCount, id: \.self) { slot in
                slotButton(slot)
            }
            Spacer(minLength: 8)
            actionButton("Comment", systemImage: "text.bubble", help: "Comment on this Shot") {
                preview.openEditor(focusingComment: true)
            }
            actionButton("Copy", systemImage: "doc.on.doc", help: "Copy and file this Shot") {
                preview.copyAndFile()
            }
            actionButton("Discard", systemImage: "xmark", help: "Discard this Shot") {
                preview.discard()
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: .medium))
        .frame(height: Self.actionsHeight)
    }

    /// One of the actions beside the Slot strip: its icon alone, in the same square hit
    /// frame as a Slot button, so the whole row reads as one line of buttons.
    private func actionButton(
        _ title: String,
        systemImage: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .help(help)
        .accessibilityLabel(title)
    }

    /// One Slot of the strip: a click files the Shot into it and makes it current.
    private func slotButton(_ slot: Int) -> some View {
        let isCurrent = slot == preview.currentSlot
        return Button { preview.file(into: slot) } label: {
            Text("\(slot)")
                .foregroundStyle(isCurrent ? Color.white : Color.primary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(isCurrent ? Color.accentColor : Color.primary.opacity(0.1)))
        }
        .help("File into Slot \(slot)")
    }

    // MARK: - Flights

    /// Where the card rests, in this stage's coordinates: the top-left of the screen the
    /// Shot came from is (0, 0) and y grows down.
    private var cardFrame: CGRect {
        CGRect(
            x: screen.frame.width - Self.trailingInset(on: screen) - Self.size.width,
            y: Self.topInset(on: screen),
            width: Self.size.width,
            height: Self.size.height
        )
    }

    /// Where the Shot rests inside the card.
    private var imageFrame: CGRect {
        CGRect(
            x: cardFrame.minX + Self.padding,
            y: cardFrame.minY + Self.padding,
            width: Self.imageSize.width,
            height: Self.imageSize.height
        )
    }

    /// Where the countdown and the actions rest, under the Shot.
    private var panesFrame: CGRect {
        CGRect(
            x: cardFrame.minX + Self.padding,
            y: imageFrame.maxY + Self.spacing,
            width: Self.imageSize.width,
            height: Self.countdownHeight + Self.spacing + Self.actionsHeight
        )
    }

    /// Where the Shot was captured, in this stage's coordinates.
    private var capturedFrame: CGRect {
        guard let origin = preview.origin else { return cardFrame }
        return local(origin.rect)
    }

    /// Where the glass is on its way: from the captured rect to the card, or from the card
    /// into the Menu bar icon, or away.
    private var glassFlight: MorphFlight {
        switch preview.phase {
        case .arriving, .resting:
            MorphFlight(
                from: capturedFrame,
                to: cardFrame,
                fromRadius: 0,
                toRadius: Self.cornerRadius
            )
        case .filing:
            MorphFlight(
                from: cardFrame,
                to: iconFrame,
                fromRadius: Self.cornerRadius,
                toRadius: Self.iconCornerRadius
            )
        case .discarding:
            MorphFlight(
                from: cardFrame,
                to: Self.dropped(cardFrame),
                fromRadius: Self.cornerRadius,
                toRadius: Self.cornerRadius * Self.discardScale
            )
        }
    }

    /// Where the Shot is on its way: the same flights, inside the glass.
    private var shotFlight: MorphFlight {
        switch preview.phase {
        case .arriving, .resting:
            MorphFlight(
                from: capturedFrame,
                to: imageFrame,
                fromRadius: 0,
                toRadius: Self.shotCornerRadius
            )
        case .filing:
            MorphFlight(
                from: imageFrame,
                to: iconFrame,
                fromRadius: Self.shotCornerRadius,
                toRadius: Self.iconCornerRadius
            )
        case .discarding:
            MorphFlight(
                from: imageFrame,
                to: Self.dropped(imageFrame),
                fromRadius: Self.shotCornerRadius,
                toRadius: Self.shotCornerRadius * Self.discardScale
            )
        }
    }

    /// Where a discarded Shot lands: the same shape, a fifth smaller and 40 pt lower.
    private static func dropped(_ rect: CGRect) -> CGRect {
        CGRect(
            x: rect.midX - rect.width * discardScale / 2,
            y: rect.midY - rect.height * discardScale / 2 + drop,
            width: rect.width * discardScale,
            height: rect.height * discardScale
        )
    }

    /// Where a filed Shot lands: the Menu bar icon, in this stage's coordinates.
    ///
    /// The icon is the app's status item. When it sits on another screen the Shot would
    /// fly off this one, so the icon's place in the menu bar is copied onto this screen
    /// and the Shot still lands in the corner beside the menu bar.
    private var iconFrame: CGRect {
        guard let icon = preview.iconFrame?() else {
            return CGRect(
                x: screen.frame.width - Self.margin - Self.iconSize.width,
                y: 0,
                width: Self.iconSize.width,
                height: Self.iconSize.height
            )
        }
        guard let iconScreen = NSScreen.screens.first(where: {
            $0.frame.contains(CGPoint(x: icon.midX, y: icon.midY))
        }), iconScreen.displayID != screen.displayID else {
            return local(icon)
        }
        return local(NSRect(
            x: screen.frame.maxX - (iconScreen.frame.maxX - icon.minX),
            y: screen.frame.maxY - (iconScreen.frame.maxY - icon.minY),
            width: icon.width,
            height: icon.height
        ))
    }

    /// A rect in AppKit's screen space, in this stage's coordinates.
    private func local(_ rect: NSRect) -> CGRect {
        CGRect(
            x: rect.minX - screen.frame.minX,
            y: screen.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }
}
