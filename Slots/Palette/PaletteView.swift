import AppKit
import SlotsKit
import SwiftUI
import UniformTypeIdentifiers

struct PaletteView: View {
    let palette: Palette
    let screen: NSScreen

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let selectionAnimation = Animation.easeOut(duration: 0.22)
    /// How much of a QR code's decoded payload a Shot menu item shows, when the Shot holds several.
    private static let qrLabelCharacters = 40

    private var panelFrame: CGRect { palette.panelFrame }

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
        .dragContainer(for: SlotDragFile.self) { slotNumbers in
            slotNumbers.first.map(palette.slotDragFiles) ?? []
        }
        .dragContainer(for: ShotDragFile.self) { shotIDs in
            palette.shotDragFiles(shotIDs)
        }
        .onDragSessionUpdated { palette.dragSessionUpdated($0) }
        .onDrop(of: [.png, .fileURL], delegate: PaletteDropTarget(palette: palette))
    }

    private var glass: some View {
        Color.clear
            .glassEffect(
                .regular,
                in: RoundedRectangle(cornerRadius: PaletteLayout.cornerRadius, style: .continuous)
            )
            .contentShape(Rectangle())
    }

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
                    .draggable(containerItemID: slot)
            }
        }
        .contextMenu { slotMenu(slot) }
        .slotHelp(chipHelp(slot), placement: .below)
    }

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

    private func shotMenu(_ id: Shot.ID) -> some View {
        let qr = palette.qrPayloads(id)
        return Group {
            Button("Copy") { palette.copy(id) }
            Button("Copy Image") { palette.copyImage(id) }
            Button("Copy Comment") { palette.copyComment(id) }
                .disabled(!palette.canCopyComment(id))
            ForEach(qr, id: \.decoded) { payload in
                Button(qrLabel(payload, of: qr)) { palette.useQR(payload) }
            }
            Menu("Move to…") {
                ForEach(otherSlots(than: id), id: \.self) { slot in
                    Button(palette.slotLabel(slot)) { palette.moveShot(id, to: slot) }
                }
            }
            Divider()
            Button("Delete") { palette.deleteShot(id) }
        }
    }

    /// A Shot's QR item says what it does, and which code it is when the Shot holds several.
    private func qrLabel(_ payload: QRPayload, of codes: [QRPayload]) -> String {
        guard codes.showsMenu else { return payload.title }
        let decoded = payload.decoded
        guard decoded.count > Self.qrLabelCharacters else { return "\(payload.title) · \(decoded)" }
        let short = decoded.prefix(Self.qrLabelCharacters - 1)
        return "\(payload.title) · \(short)…"
    }

    private func otherSlots(than id: Shot.ID) -> [Int] {
        let held = palette.slotHolding(id)
        return (1...Library.slotCount).filter { $0 != held }
    }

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
        .animation(reduceMotion ? nil : Self.selectionAnimation, value: palette.selected)
        .id(palette.currentSlot)
    }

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
                if NSEvent.modifierFlags.contains(.command) {
                    palette.toggleMark(at: distance)
                } else {
                    palette.selectCard(at: distance)
                }
            }
            .draggable(containerItemID: card.id)
            .contextMenu { shotMenu(card.id) }
            .help(distance == 0 ? "Selected Shot" : "Select this Shot")
            .transition(cardTransition(distance))
            .position(x: frame.midX, y: frame.midY)
            .zIndex(Double(card.depth))
    }

    // A fixed offset, not `.move(edge:)`: that transition throws the card off the edge of the
    // container it lands in, and the card is positioned in the stage.
    private func cardTransition(_ distance: Int) -> AnyTransition {
        let step = palette.stack.size(at: distance).height / 2
        return .offset(y: distance < 0 ? -step : step).combined(with: .opacity)
    }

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
                .draggable(containerItemID: id)
                .contextMenu { shotMenu(id) }
                .position(x: frame.midX, y: frame.midY)
        } else {
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(width: frame.width, height: frame.height)
                .clipShape(
                    RoundedRectangle(cornerRadius: PaletteLayout.cardCornerRadius, style: .continuous)
                )
                .position(x: frame.midX, y: frame.midY)
        }
    }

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
        .contentShape(Rectangle())
        .position(x: size.width / 2, y: size.height / 2)
    }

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

    private var commentField: some View {
        let frame = PaletteLayout.commentFrame(showingBanner: showsBanner)
        return PaletteCommentField(palette: palette)
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
    }
}

private struct PaletteDropTarget: DropDelegate {
    let palette: Palette

    func validateDrop(info: DropInfo) -> Bool { palette.isDraggingShot }

    func performDrop(info: DropInfo) -> Bool { palette.isDraggingShot }
}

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
        // The field joins the panel in the update that starts the rename, so the keyboard asked
        // for on the spot lands before the field is there and is dropped; a turn later it sticks.
        .onAppear {
            Task { @MainActor in isFocused = true }
        }
        .accessibilityLabel("Slot name")
    }
}
