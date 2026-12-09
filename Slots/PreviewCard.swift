import AppKit
import SlotsKit
import SwiftUI

/// The Preview's card: the captured Shot, the countdown to filing, and the actions that
/// file, copy, or discard it.
///
/// It draws in the top-right corner of the screen the Shot came from, on that screen's
/// stage. The card is a fixed size so the Preview can take the mouse over exactly the
/// rect it draws.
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

    /// The space between the screen's top edge and the card.
    static func topInset(on screen: NSScreen) -> CGFloat {
        screen.frame.maxY - screen.visibleFrame.maxY + margin
    }

    /// The space between the screen's right edge and the card; the Dock may sit there.
    static func trailingInset(on screen: NSScreen) -> CGFloat {
        screen.frame.maxX - screen.visibleFrame.maxX + margin
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
            card
                .padding(.top, Self.topInset(on: screen))
                .padding(.trailing, Self.trailingInset(on: screen))
        }
        .frame(width: screen.frame.width, height: screen.frame.height)
    }

    private var card: some View {
        VStack(spacing: 8) {
            image
            countdown
            actions
        }
        .padding(10)
        .frame(width: Self.size.width, height: Self.size.height)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        // Hovering pauses the countdown. Entering is noticed by the Preview's poll, which
        // is what lets this view have the mouse at all; leaving is taken here, at once.
        .onHover { isHovering in
            if !isHovering {
                preview.pointerLeftCard()
            }
        }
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
                Color.primary.opacity(0.08)
            }
        }
        .frame(width: Self.imageSize.width, height: Self.imageSize.height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { preview.openEditor() }
        .onDrag { preview.dragOut() ?? NSItemProvider() }
        .help("Open the editor")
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
        .frame(height: 3)
        .accessibilityLabel("Time left before the Shot is filed")
    }

    private var actions: some View {
        HStack(spacing: 6) {
            ForEach(1...Library.slotCount, id: \.self) { slot in
                slotButton(slot)
            }
            Spacer(minLength: 8)
            Button { preview.copyAndFile() } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            .help("Copy and file this Shot")
            Button { preview.discard() } label: {
                Image(systemName: "xmark")
            }
            .help("Discard this Shot")
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: .medium))
        .frame(height: 28)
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
}
