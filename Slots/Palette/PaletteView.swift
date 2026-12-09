import AppKit
import SlotsKit
import SwiftUI

/// The palette's panel: the Slot chips across the top, the viewed Slot's Shots in a flat
/// narrowing stack on the left, the large view of the selected Shot with its Comment under it,
/// and the footer the palette's actions arrive in (spec 24, Palette).
///
/// Everything is placed by `PaletteLayout`, so the panel's shape does not depend on measuring a
/// drawn view: the stage coordinates put the panel where the pointer is, and each part sits at
/// the rect the rules give it.
struct PaletteView: View {
    let palette: Palette
    let screen: NSScreen

    /// The panel's frame in the stage's coordinates, which is also what the palette hit-tests
    /// the pointer against.
    private var panelFrame: CGRect {
        PaletteLayout.panelFrame(on: PaletteScreen(screen))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            panel
                .frame(width: PaletteLayout.size.width, height: PaletteLayout.size.height)
                .position(x: panelFrame.midX, y: panelFrame.midY)
        }
        .frame(width: screen.frame.width, height: screen.frame.height)
    }

    private var panel: some View {
        ZStack(alignment: .topLeading) {
            glass
            chips
            cards
            large
            comment
        }
        .frame(
            width: PaletteLayout.size.width,
            height: PaletteLayout.size.height,
            alignment: .topLeading
        )
    }

    // MARK: - The glass

    private var glass: some View {
        Color.clear
            .glassEffect(
                .regular,
                in: RoundedRectangle(cornerRadius: PaletteLayout.cornerRadius, style: .continuous)
            )
            .contentShape(Rectangle())
    }

    // MARK: - The Slot chips

    /// Five chips across the top: the number, the name, and the Current Slot marked. A click
    /// views the Slot, which makes it current.
    private var chips: some View {
        ForEach(1...Library.slotCount, id: \.self) { slot in
            let frame = PaletteLayout.chipFrame(slot)
            chip(slot)
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
        }
    }

    private func chip(_ slot: Int) -> some View {
        let isCurrent = slot == palette.currentSlot
        return Button { palette.viewSlot(slot) } label: {
            HStack(spacing: 5) {
                Text("\(slot)")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
                Text(palette.slotLabel(slot))
                    .font(.system(size: 11, weight: isCurrent ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isCurrent ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isCurrent ? "Slot \(slot), the Current Slot" : "View Slot \(slot)")
    }

    // MARK: - The stack

    /// The viewed Slot's Shots, the selected one centred and each step away smaller and behind.
    /// The card under the pointer comes forward in place, at full size: it is drawn last, and the
    /// rest are layered by their distance from it (spec 24, Palette, pointer).
    private var cards: some View {
        let geometry = palette.stack
        let index = palette.selectedIndex
        let count = palette.shots.count
        let hovered = palette.hovered
        let order = geometry.drawOrder(above: index, below: count - index - 1, hovered: hovered)
        return ForEach(order, id: \.self) { distance in
            card(
                distance,
                size: distance == hovered ? geometry.card : geometry.size(at: distance)
            )
        }
    }

    private func card(_ distance: Int, size: CGSize) -> some View {
        let frame = palette.stack.frame(at: distance)
        let index = palette.selectedIndex + distance
        let id = palette.shots.indices.contains(index) ? palette.shots[index] : nil
        return thumbnail(for: id)
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: PaletteLayout.cardCornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: PaletteLayout.cardCornerRadius, style: .continuous)
                    .strokeBorder(
                        distance == 0 ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.12),
                        lineWidth: 1
                    )
            }
            .contentShape(Rectangle())
            .onTapGesture { palette.selectCard(at: distance) }
            .help(distance == 0 ? "Selected Shot" : "Select this Shot")
            .position(x: frame.midX, y: frame.midY)
    }

    /// One Shot's image, or a placeholder while it loads or when the Shot is not there.
    private func thumbnail(for id: Shot.ID?) -> some View {
        Group {
            if let id, let image = palette.thumbnails[id] {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Rectangle().fill(Color.primary.opacity(0.08))
            }
        }
    }

    // MARK: - The large view

    /// The selected Shot at full size, or the way to fill an empty Slot, which names the
    /// Capture Hotkey as the recorder prints it (spec 24, story 102).
    @ViewBuilder
    private var large: some View {
        let frame = PaletteLayout.largeImageFrame
        if palette.shots.isEmpty {
            Text("No Shots yet. Press \(palette.captureBinding) to capture")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(width: frame.width - 32, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
        } else if let image = palette.image {
            Image(decorative: image, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: frame.width, height: frame.height)
                .clipShape(
                    RoundedRectangle(cornerRadius: PaletteLayout.cardCornerRadius, style: .continuous)
                )
                .position(x: frame.midX, y: frame.midY)
        } else {
            // The Shot's image is on its way: the room it takes stays empty rather than
            // collapsing, so the panel does not jump when it lands.
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(width: frame.width, height: frame.height)
                .clipShape(
                    RoundedRectangle(cornerRadius: PaletteLayout.cardCornerRadius, style: .continuous)
                )
                .position(x: frame.midX, y: frame.midY)
        }
    }

    /// The selected Shot's Comment, read out under it. The field that edits it, and the glass
    /// footer under this, arrive with app-palette-actions.
    @ViewBuilder
    private var comment: some View {
        let frame = PaletteLayout.commentFrame
        Text(palette.shot?.comment ?? "")
            .font(.system(size: PaletteLayout.commentFontSize))
            .foregroundStyle(.secondary)
            .frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .clipped()
            .position(x: frame.midX, y: frame.midY)
    }
}
