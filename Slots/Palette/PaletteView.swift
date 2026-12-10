import AppKit
import SlotsKit
import SwiftUI
import UniformTypeIdentifiers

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

    /// Whether the system asks for less motion. The stack's cards jump to their new places
    /// instead of sliding, as they always did.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How a selection move looks: short and eased out, so scrolling fast interrupts a card on
    /// its way instead of queueing behind it (spec 24, Palette, the stack).
    private static let selectionAnimation = Animation.easeOut(duration: 0.22)

    /// The panel's frame in the stage's coordinates, which is also what the palette hit-tests
    /// the pointer against. It is the palette's own, so the two cannot disagree.
    private var panelFrame: CGRect { palette.panelFrame }

    /// Whether the Hotkey-conflict banner shows, which moves everything below it down a row.
    private var showsBanner: Bool { palette.hasHotkeyConflict }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            panel
                .frame(width: palette.panelSize.width, height: palette.panelSize.height)
                .position(x: panelFrame.midX, y: panelFrame.midY)
        }
        .frame(width: screen.frame.width, height: screen.frame.height)
    }

    private var panel: some View {
        ZStack(alignment: .topLeading) {
            glass
            banner
            chips
            cards
            large
            commentField
            footer
            deleteToast
            clearConfirmation
            if palette.isShowingKeyHints { keyHints }
        }
        .frame(
            width: palette.panelSize.width,
            height: palette.panelSize.height,
            alignment: .topLeading
        )
        // A chip's drag carries the Slot's files, one item per Shot (spec 24, stories 110, 121),
        // and a card's carries the Shot's, so the file is rendered only when a drop reads it.
        .dragContainer(for: SlotDragFile.self) { slotNumbers in
            slotNumbers.first.map(palette.slotDragFiles) ?? []
        }
        .dragContainer(for: ShotDragFile.self) { shotIDs in
            palette.shotDragFiles(shotIDs)
        }
        .onDragSessionUpdated { palette.dragSessionUpdated($0) }
        // The panel takes its own Shot drags and no other app's drag.
        .onDrop(of: [.png, .fileURL], delegate: PaletteDropTarget(palette: palette))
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

    // MARK: - The Hotkey banner

    /// One line above the chips while another app holds a Hotkey, naming it and offering the way
    /// to change it (spec 24, story 105).
    @ViewBuilder
    private var banner: some View {
        if showsBanner {
            let frame = PaletteLayout.bannerFrame
            HStack(spacing: 8) {
                Text(palette.hotkeyBanner)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button("Change…") { palette.openSettings() }
                    .buttonStyle(.glass)
                    .controlSize(.mini)
                    .help("Change the Hotkey in Settings")
            }
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
        }
    }

    // MARK: - The Slot chips

    /// Five chips across the top: the number, the name, and the Current Slot marked. A click
    /// views the Slot, which makes it current.
    private var chips: some View {
        ForEach(1...Library.slotCount, id: \.self) { slot in
            let frame = PaletteLayout.chipFrame(slot, showingBanner: showsBanner)
            chip(slot)
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
        }
    }

    private func chip(_ slot: Int) -> some View {
        Group {
            if palette.renamingSlot == slot {
                chipBody(slot)
            } else {
                Button { palette.viewSlot(slot) } label: { chipBody(slot) }
                    .buttonStyle(.plain)
                    // A chip dragged out of Slots carries its Slot's files; an empty Slot has
                    // none, so its chip never starts a drag (spec 24, stories 113, 121).
                    .draggable(containerItemID: slot)
            }
        }
        .contextMenu { slotMenu(slot) }
        .help(chipHelp(slot))
    }

    /// One chip's content: the number, then either the name or the field renaming it
    /// (spec 24, story 99).
    private func chipBody(_ slot: Int) -> some View {
        let isCurrent = slot == palette.currentSlot
        let isDropTarget = palette.dropTarget == .chip(slot)
        let fill = isDropTarget
            ? Color.accentColor.opacity(0.35)
            : isCurrent ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05)
        return HStack(spacing: 5) {
            Text("\(slot)")
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
            if palette.renamingSlot == slot {
                SlotRenameField(palette: palette)
            } else {
                Text(palette.slotLabel(slot))
                    .font(.system(size: 11, weight: isCurrent ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(fill)
        }
        .contentShape(Rectangle())
    }

    private func chipHelp(_ slot: Int) -> String {
        slot == palette.currentSlot ? "Slot \(slot), the Current Slot" : "View Slot \(slot)"
    }

    // MARK: - The menus

    /// A Shot's menu, on its card and on the large view: the three ways to copy it, the way to
    /// another Slot, and Delete (spec 24, Palette, Slot management).
    private func shotMenu(_ id: Shot.ID) -> some View {
        Group {
            Button("Copy") { palette.copy(id) }
            Button("Copy Image") { palette.copyImage(id) }
            Button("Copy Comment") { palette.copyComment(id) }
                .disabled(!palette.canCopyComment(id))
            Menu("Move to…") {
                ForEach(otherSlots(than: id), id: \.self) { slot in
                    Button(palette.slotLabel(slot)) { palette.moveShot(id, to: slot) }
                }
            }
            Divider()
            Button("Delete") { palette.deleteShot(id) }
        }
    }

    /// The four Slots a Shot can be moved to: every one but the Slot it already sits in.
    private func otherSlots(than id: Shot.ID) -> [Int] {
        let held = palette.slotHolding(id)
        return (1...Library.slotCount).filter { $0 != held }
    }

    /// A Slot's menu, on its chip: the two ways to copy the Slot, Rename, and Clear Slot
    /// (spec 24, Palette, Slot management). An empty Slot copies nothing.
    private func slotMenu(_ slot: Int) -> some View {
        Group {
            Button("Copy Slot") { palette.copySlot(slot) }
                .disabled(!palette.hasShots(slot))
            Button("Copy Slot Comments") { palette.copySlotComments(slot) }
                .disabled(!palette.canCopySlotComments(slot))
            Divider()
            Button("Rename") { palette.startRename(slot) }
            Button("Clear Slot…") { palette.requestClearSlot(slot) }
                .disabled(!palette.hasShots(slot))
        }
    }

    // MARK: - The stack

    /// The viewed Slot's Shots, the selected one centred and each step away smaller and behind.
    /// The card under the pointer comes forward in place, at full size: it is drawn last, and the
    /// rest are layered by their distance from it (spec 24, Palette, pointer).
    ///
    /// A card is a Shot rather than a place in the stack, so a selection move takes each card to
    /// its new place with an animation instead of swapping the images of fixed slots.
    private var cards: some View {
        let shots = palette.shots
        let drawn = palette.stack.cards(
            selected: palette.selectedIndex,
            count: shots.count,
            hovered: palette.hovered
        )
        let cards = drawn.enumerated().map { depth, card in
            StackCard(id: shots[card.index], distance: card.distance, depth: depth)
        }
        return ZStack {
            ForEach(cards) { card in
                self.card(card)
            }
        }
        // A selection move is the only thing that slides the cards: the pointer brings one
        // forward in place, and the stack is keyed by the Slot it draws, so viewing another Slot
        // swaps the whole set at once instead of sliding this one's cards about on the way out.
        .animation(reduceMotion ? nil : Self.selectionAnimation, value: palette.selected)
        .id(palette.currentSlot)
    }

    /// A card the stack draws: the Shot it is, how far it sits from the selection, and where it
    /// falls in the draw order. The Shot is the card's identity, which is what keeps a card's
    /// view alive while the selection moves.
    private struct StackCard: Identifiable {
        let id: Shot.ID
        let distance: Int
        let depth: Int
    }

    private func card(_ card: StackCard) -> some View {
        let distance = card.distance
        let frame = palette.stack.frame(at: distance)
        let size = distance == palette.hovered ? palette.stack.card : palette.stack.size(at: distance)
        return thumbnail(for: card.id)
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: PaletteLayout.cardCornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: PaletteLayout.cardCornerRadius, style: .continuous)
                    .strokeBorder(
                        distance == 0 ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.12),
                        lineWidth: 1
                    )
            }
            .overlay(alignment: .topTrailing) {
                // A marked card says so: the mark decides what Copy copies, so it is on the card
                // and not only in the footer's count.
                if palette.marked.contains(card.id) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.accentColor)
                        .padding(6)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                // `⌘`-click marks the Shot where a plain click only selects it (spec 24,
                // Palette, marks).
                if NSEvent.modifierFlags.contains(.command) {
                    palette.toggleMark(at: distance)
                } else {
                    palette.selectCard(at: distance)
                }
            }
            // A card dragged within the stack reorders it; dragged out of Slots it is the Shot's
            // PNG, read only if a drop asks for it (spec 24, stories 96, 121).
            .draggable(containerItemID: card.id)
            .contextMenu { shotMenu(card.id) }
            .help(distance == 0 ? "Selected Shot" : "Select this Shot")
            // A card that scrolls out of the window the stack draws goes the way it came.
            .transition(cardTransition(distance))
            .position(x: frame.midX, y: frame.midY)
            // The layering is the draw order, which hover changes in place and a selection move
            // changes at once: the card that comes forward is in front from the first frame.
            .zIndex(Double(card.depth))
    }

    /// How a card enters and leaves the stack: it slides in from, or back out towards, the side
    /// it sits on by one stack step, fading as it goes, so the window past three each side does
    /// not pop.
    ///
    /// The step is a fixed offset, not a `.move(edge:)` transition: `.move` throws the card off
    /// the edge of whatever container it lands in, and the card is positioned in the stage, so it
    /// crossed the screen instead of the stack.
    private func cardTransition(_ distance: Int) -> AnyTransition {
        let step = palette.stack.size(at: distance).height / 2
        return .offset(y: distance < 0 ? -step : step).combined(with: .opacity)
    }

    /// One Shot's image, or a placeholder while it loads.
    private func thumbnail(for id: Shot.ID) -> some View {
        Group {
            if let image = palette.thumbnails[id] {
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
        let frame = PaletteLayout.largeImageFrame(showingBanner: showsBanner)
        if palette.shots.isEmpty {
            Text("No Shots yet. Press \(palette.captureBinding) to capture")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(width: frame.width - 32, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
        } else if let image = palette.image, let id = palette.selectedShot {
            Image(decorative: image, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: frame.width, height: frame.height)
                .clipShape(
                    RoundedRectangle(cornerRadius: PaletteLayout.cardCornerRadius, style: .continuous)
                )
                // The large view is the Shot too: dragged onto a chip it moves, dragged out of
                // Slots it is Copy's PNG (spec 24, stories 97, 121).
                .draggable(containerItemID: id)
                .contextMenu { shotMenu(id) }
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

    // MARK: - The footer

    /// The actions the Shot is for, with their keys in secondary monospaced text after the label,
    /// and the way to the hints (spec 24, stories 95 and 101).
    private var footer: some View {
        let frame = PaletteLayout.footerFrame(showingBanner: showsBanner)
        return HStack(spacing: 8) {
            action(
                palette.markedCount > 0 ? "Copy \(palette.markedCount)" : "Copy",
                shortcut: "⌘C",
                enabled: palette.hasShot
            ) { palette.copyShot() }
            action("Edit", shortcut: "↩", enabled: palette.hasShot) { palette.editShot() }
            Spacer(minLength: 12)
            Button { palette.toggleKeyHints() } label: {
                Text("? keys")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Show every palette key")
        }
        .frame(width: frame.width, height: frame.height, alignment: .leading)
        .position(x: frame.midX, y: frame.midY)
    }

    /// One glass footer button: the label, then its shortcut in secondary monospaced text.
    private func action(
        _ label: String,
        shortcut: String,
        enabled: Bool,
        perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) {
            HStack(spacing: 5) {
                Text(label)
                Text(shortcut)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 12))
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .disabled(!enabled)
    }

    // MARK: - The key hints

    /// Every palette key, over the panel, while `?` is on (spec 24, story 101).
    private var keyHints: some View {
        let size = palette.panelSize
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Keys")
                    .font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 0)
                Text("? again to close")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            ForEach(PaletteKeyRules.hints, id: \.keys) { hint in
                HStack(spacing: 10) {
                    Text(hint.keys)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(width: 64, alignment: .leading)
                    Text(hint.action)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(PaletteLayout.padding)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: PaletteLayout.cornerRadius, style: .continuous)
                .fill(.regularMaterial)
        }
        // The overlay is the panel for now: a click on it belongs to it, not to what it covers.
        .contentShape(Rectangle())
        .position(x: size.width / 2, y: size.height / 2)
    }

    // MARK: - The toast and the confirmation

    /// The undo toast: one line saying what went, and the way back, for five seconds
    /// (spec 24, story 98). It shares the footer's row, so a delete moves nothing.
    @ViewBuilder
    private var deleteToast: some View {
        if palette.deletedForUndo != nil {
            let frame = PaletteLayout.toastFrame(showingBanner: showsBanner)
            HStack(spacing: 10) {
                Text("Shot deleted")
                    .font(.system(size: 11))
                Spacer(minLength: 0)
                Button("Undo") { palette.undoDelete() }
                    .buttonStyle(.glass)
                    .controlSize(.mini)
                    .help("Bring the Shot back")
            }
            .padding(.horizontal, 10)
            .frame(width: frame.width, height: frame.height)
            .glassEffect(.regular, in: Capsule())
            .position(x: frame.midX, y: frame.midY)
        }
    }

    /// Clear Slot asks before it deletes, naming the count and the Slot (spec 24, story 100).
    /// Its card covers the panel and takes the clicks under it, so nothing behind it is pressed
    /// while the question stands.
    @ViewBuilder
    private var clearConfirmation: some View {
        if palette.isConfirmingClear {
            let frame = PaletteLayout.confirmationFrame()
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {}
                VStack(spacing: 14) {
                    Text(palette.clearSlotQuestion)
                        .font(.system(size: 12, weight: .medium))
                        .multilineTextAlignment(.center)
                    HStack(spacing: 8) {
                        Button("Cancel") { palette.cancelClearSlot() }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                        Button("Clear") { palette.confirmClearSlot() }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                    }
                }
                .padding(16)
                .frame(width: frame.width, height: frame.height)
                .glassEffect(
                    .regular,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .position(x: frame.midX, y: frame.midY)
            }
            .frame(width: palette.panelSize.width, height: palette.panelSize.height)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Clear Slot")
        }
    }

    /// The selected Shot's Comment, in the field under it. The panel's key handler decides when
    /// the field has the keys, so the field itself only follows the palette's focus.
    private var commentField: some View {
        let frame = PaletteLayout.commentFrame(showingBanner: showsBanner)
        return PaletteCommentField(palette: palette)
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
    }
}

/// The panel's drop target: another app's drag is not the panel's own, so it is refused here, and
/// never reaches the panel's glass (spec 24, stories 96–97, 121).
///
/// Where one of the panel's own Shots lands is not decided here: macOS 26 hands an in-app drag to
/// the drag session and not to this delegate, so the panel reads the target while the drag is in
/// flight and lands it when the session says it ended.
private struct PaletteDropTarget: DropDelegate {
    let palette: Palette

    func validateDrop(info: DropInfo) -> Bool { palette.isDraggingShot }

    func performDrop(info: DropInfo) -> Bool { palette.isDraggingShot }
}

/// A Slot's name while it is being renamed: a plain field on its chip, `↩` to keep the name and
/// `Esc` to leave it as it was (spec 24, story 99).
///
/// The panel's key handler owns the two ways out, so the field only follows
/// `Palette.renamingSlot` and reports what is typed.
private struct SlotRenameField: View {
    let palette: Palette

    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(
            "Slot name",
            text: Binding(
                get: { palette.renameDraft },
                set: { palette.setRenameDraft($0) }
            )
        )
        .textFieldStyle(.plain)
        .font(.system(size: 11, weight: .semibold))
        .focused($isFocused)
        .onAppear { isFocused = palette.isRenaming }
        .onChange(of: palette.isRenaming) { _, renaming in isFocused = renaming }
        .accessibilityLabel("Slot name")
    }
}
