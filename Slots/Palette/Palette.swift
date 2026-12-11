import AppKit
import Carbon.HIToolbox
import Observation
import SlotsKit
import SwiftUI

@MainActor
@Observable
final class Palette {
    private static let thumbnailPixels = 400
    private static let largePixels = 1200
    private static let tick: TimeInterval = 1 / 30

    var currentSlot: Int { store.library.currentSlot }

    var shots: [Shot.ID] { store.library.slots[currentSlot - 1].shots }

    private(set) var isOpen = false
    private(set) var screen: NSScreen?
    private(set) var selected: Shot.ID?
    private(set) var marked: Set<Shot.ID> = []
    private(set) var thumbnails: [Shot.ID: CGImage] = [:]
    private(set) var qr: [Shot.ID: [QRPayload]] = [:]
    private(set) var image: CGImage?
    private(set) var hovered: Int?
    private(set) var comment = ""
    var isCommentFocused = false
    private(set) var isShowingKeyHints = false
    private(set) var deletedForUndo: Shot.ID?
    private(set) var renamingSlot: Int?
    private(set) var renameDraft = ""
    private(set) var clearingSlot: Int?
    private(set) var draggingShot: Shot.ID?
    private(set) var dropTarget: PaletteDropSpot?
    private let dragCopies = DragCopies<DragRenderKey>(discard: { files in
        for folder in Set(files.map { $0.deletingLastPathComponent() }) {
            try? FileManager.default.removeItem(at: folder)
        }
    })
    private var dragNumber = 0

    private enum DragRenderKey: Hashable {
        case shot(Shot.ID)
        case slot(Int)
    }

    var onOpenEditor: ((Shot.ID, EditorHandover) -> Void)?

    private static let commentWriteDelay = Duration.milliseconds(300)
    private static let deleteUndoWindow = Duration.seconds(5)

    private let store: Store
    private let stage: Stage
    private let hotkeys: Hotkeys
    private var commentShot: Shot.ID?
    private var commentWrite: Task<Void, Never>?
    private var deleteUndoTimer: Task<Void, Never>?
    var menuBarIconFrame: (() -> CGRect?)?
    private let owner = Stage.Owner()
    private var timer: Timer?
    private var takesMouse = false
    private var scrolling = PaletteScrolling()
    private var clickMonitor: Any?
    private var scrollMonitor: Any?
    private var loadGeneration = 0
    private var shotsGeneration = 0
    private var qrGeneration = 0

    init(store: Store, stage: Stage, hotkeys: Hotkeys = .shared) {
        self.store = store
        self.stage = stage
        self.hotkeys = hotkeys
        owner.onEvicted = { [weak self] in self?.evicted() }
    }

    func slotLabel(_ slotNumber: Int) -> String {
        store.library.label(forSlot: slotNumber)
    }

    func shotCount(in slotNumber: Int) -> Int {
        store.library.slots[slotNumber - 1].shots.count
    }

    var isRenaming: Bool { renamingSlot != nil }

    var isConfirmingClear: Bool { clearingSlot != nil }

    var clearSlotQuestion: String {
        let slot = clearingSlot ?? currentSlot
        let count = shotCount(in: slot)
        return "Clear \(count) Shot\(count == 1 ? "" : "s") from '\(slotLabel(slot))'?"
    }

    var selectedShot: Shot.ID? {
        let shots = shots
        guard let selected, shots.contains(selected) else { return shots.first }
        return selected
    }

    var selectedIndex: Int {
        let shots = shots
        guard let id = selectedShot, let index = shots.firstIndex(of: id) else { return 0 }
        return index
    }

    var markedShots: [Shot.ID] { shots.filter(marked.contains) }

    var markedCount: Int { markedShots.count }

    var captureBinding: String { hotkeys.settings.capture.display }

    var hasShot: Bool { selectedShot != nil }

    var panelFrame: CGRect {
        guard let screen else { return .zero }
        return PaletteLayout.panelFrame(on: PaletteScreen(screen), showingBanner: hasHotkeyConflict)
    }

    var panelSize: CGSize { PaletteLayout.size(showingBanner: hasHotkeyConflict) }

    var hasHotkeyConflict: Bool {
        hotkeys.capture == .inUseByAnotherApp || hotkeys.openPalette == .inUseByAnotherApp
    }

    var hotkeyBanner: String {
        var held: [String] = []
        if hotkeys.capture == .inUseByAnotherApp {
            held.append("Capture \(hotkeys.settings.capture.display)")
        }
        if hotkeys.openPalette == .inUseByAnotherApp, let binding = hotkeys.settings.openPalette {
            held.append("Open palette \(binding.display)")
        }
        return "In use by another app: \(held.joined(separator: ", "))"
    }

    var keyState: PaletteKeyState {
        PaletteKeyState(
            isCommentFocused: isCommentFocused,
            isRenaming: isRenaming,
            isConfirmingClear: isConfirmingClear,
            hasShot: hasShot,
            hasMarks: !markedShots.isEmpty,
            canCopySlot: store.canCopySlot(currentSlot),
            canUndoDelete: deletedForUndo != nil
        )
    }

    var stack: PaletteStack { PaletteStack(showingBanner: hasHotkeyConflict) }

    func toggle(on screen: NSScreen?) {
        if isOpen {
            close()
        } else {
            open(on: screen)
        }
    }

    func open(on screen: NSScreen?) {
        guard !isOpen, let screen = screen ?? NSScreen.main else { return }
        isOpen = true
        self.screen = screen
        selected = nil
        hovered = nil
        isCommentFocused = false
        isShowingKeyHints = false
        renamingSlot = nil
        clearingSlot = nil
        scrolling = PaletteScrolling()
        stage.present(owner, on: screen, keyHandler: { [weak self] event in
            self?.handleKey(event) ?? false
        }, content: { [weak self] screen in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(PaletteView(palette: self, screen: screen))
        })
        stage.makeKey(on: screen, owner: owner)
        startPolling()
        startMonitors()
        loadComment()
        loadImages()
        loadQRCodes()
        trackShots()
    }

    func close() {
        guard isOpen else { return }
        reset()
        Task {
            do {
                try await store.flush()
            } catch {
                report(error, doing: "write the Shot on close")
            }
        }
        stage.clear(owner)
    }

    func finishForQuit() {
        writeComment()
    }

    private func evicted() {
        reset()
    }

    private func reset() {
        writeComment()
        finalizeDeleteUndo()
        commentShot = nil
        comment = ""
        isCommentFocused = false
        isShowingKeyHints = false
        renamingSlot = nil
        renameDraft = ""
        clearingSlot = nil
        isOpen = false
        stopPolling()
        stopMonitors()
        endDrag()
        takesMouse = false
        selected = nil
        marked = []
        hovered = nil
        thumbnails = [:]
        qr = [:]
        image = nil
        scrolling = PaletteScrolling()
        loadGeneration += 1
        shotsGeneration += 1
        qrGeneration += 1
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let key = Self.paletteKey(for: event) else { return false }
        switch PaletteKeyRules.action(for: key, in: keyState) {
        case .viewSlot(let slot): viewSlot(slot)
        case .select(let step): self.step(step)
        case .toggleMark: toggleSelectedMark()
        case .clearMarks: clearMarks()
        case .reorderShot(let step): reorderSelected(by: step)
        case .deleteShot: deleteSelectedShot()
        case .undoDelete: undoDelete()
        case .startRename: renameViewedSlot()
        case .saveRename: commitRename()
        case .cancelRename: cancelRename()
        case .confirmClearSlot: confirmClearSlot()
        case .cancelClearSlot: cancelClearSlot()
        case .editShot: editShot()
        case .copyShot: copyShot()
        case .copySlot: copySlot()
        case .openSettings: openSettings()
        case .toggleKeyHints: toggleKeyHints()
        case .close: close()
        case .focusComment: focusComment()
        case .leaveComment: leaveComment()
        case .none: return false
        }
        return true
    }

    private static func paletteKey(for event: NSEvent) -> PaletteKey? {
        // An arrow key reports itself with `.function` and `.numericPad` held, so only the
        // modifiers that change what a key means are read.
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !flags.contains(.option), !flags.contains(.control) else { return nil }
        let command = flags.contains(.command)
        switch Int(event.keyCode) {
        case kVK_Escape:
            return command ? nil : .escape
        case kVK_Tab:
            return command ? nil : .tab
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if command { return .leaveComment }
            return flags.contains(.shift) ? nil : .edit
        case kVK_UpArrow:
            return command ? .reorder(-1) : .previous
        case kVK_DownArrow:
            return command ? .reorder(1) : .next
        case kVK_Delete, kVK_ForwardDelete:
            return command ? nil : .delete
        case kVK_ANSI_Z:
            return command && !flags.contains(.shift) ? .undo : nil
        case kVK_ANSI_R:
            return command ? .rename : nil
        case kVK_ANSI_C:
            return command ? (flags.contains(.shift) ? .copySlot : .copy) : nil
        case kVK_ANSI_Comma:
            return command ? .settings : nil
        default:
            guard !command else { return nil }
            switch event.charactersIgnoringModifiers {
            case "?": return .keyHints
            case " ": return .toggleMark
            case let characters?: return Int(characters).map(PaletteKey.slot)
            case nil: return nil
            }
        }
    }

    func viewSlot(_ slotNumber: Int) {
        guard (1...Library.slotCount).contains(slotNumber), slotNumber != currentSlot else { return }
        leaveComment()
        marked = []
        hovered = nil
        scrolling = PaletteScrolling()
        Task {
            await store.viewSlot(slotNumber)
            selected = nil
            loadComment()
            loadImages()
            loadQRCodes()
        }
    }

    func selectCard(at distance: Int) {
        select(at: selectedIndex + distance)
    }

    func toggleSelectedMark() {
        guard let id = selectedShot else { return }
        toggleMark(id)
    }

    func toggleMark(at distance: Int) {
        let shots = shots
        let index = selectedIndex + distance
        guard shots.indices.contains(index) else { return }
        toggleMark(shots[index])
    }

    func clearMarks() {
        marked = []
    }

    private func toggleMark(_ id: Shot.ID) {
        if marked.contains(id) {
            marked.remove(id)
        } else {
            marked.insert(id)
        }
    }

    private func step(_ delta: Int) {
        select(at: selectedIndex + delta)
    }

    private func select(at index: Int) {
        let shots = shots
        guard shots.indices.contains(index) else { return }
        leaveComment()
        selected = shots[index]
        hovered = nil
        loadComment()
        loadImages()
    }

    private func reorderSelected(by step: Int) {
        guard let id = selectedShot else { return }
        selected = id
        Task { await store.reorderShot(id, by: step) }
    }

    private func deleteSelectedShot() {
        guard let id = selectedShot else { return }
        deleteShot(id)
    }

    func deleteShot(_ id: Shot.ID) {
        let wasSelected = selectedShot == id
        let index = shots.firstIndex(of: id) ?? 0
        writeComment()
        do {
            try store.deleteShot(id)
        } catch {
            report(error, doing: "delete Shot \(id.uuidString)")
            return
        }
        startDeleteUndo(for: id)
        marked.remove(id)
        guard wasSelected else { return }
        selected = shots.indices.contains(index) ? shots[index] : shots.last
        hovered = nil
        loadComment()
        loadImages()
    }

    func undoDelete() {
        guard let id = deletedForUndo else { return }
        dropDeleteUndo()
        do {
            try store.undoDelete(id)
        } catch {
            report(error, doing: "bring back Shot \(id.uuidString)")
            return
        }
        selected = id
        hovered = nil
        loadComment()
        loadImages()
    }

    private func startDeleteUndo(for id: Shot.ID) {
        finalizeDeleteUndo()
        deletedForUndo = id
        deleteUndoTimer = Task { @MainActor in
            try? await Task.sleep(for: Self.deleteUndoWindow)
            guard !Task.isCancelled else { return }
            finalizeDeleteUndo()
        }
    }

    private func finalizeDeleteUndo() {
        deleteUndoTimer?.cancel()
        deleteUndoTimer = nil
        guard let id = deletedForUndo else { return }
        deletedForUndo = nil
        do {
            try store.finalizeDelete(id)
        } catch {
            report(error, doing: "finish deleting Shot \(id.uuidString)")
        }
    }

    private func dropDeleteUndo() {
        deleteUndoTimer?.cancel()
        deleteUndoTimer = nil
        deletedForUndo = nil
    }

    func renameViewedSlot() {
        startRename(currentSlot)
    }

    func startRename(_ slot: Int) {
        guard renamingSlot == nil else { return }
        leaveComment()
        renamingSlot = slot
        renameDraft = store.library.slots[slot - 1].name ?? ""
    }

    func setRenameDraft(_ text: String) {
        guard renamingSlot != nil else { return }
        renameDraft = text
    }

    func commitRename() {
        guard let slot = renamingSlot else { return }
        let name = renameDraft
        renamingSlot = nil
        renameDraft = ""
        Task { await store.renameSlot(slot, to: name) }
    }

    func cancelRename() {
        renamingSlot = nil
        renameDraft = ""
    }

    func requestClearSlot(_ slot: Int) {
        guard shotCount(in: slot) > 0 else { return }
        leaveComment()
        clearingSlot = slot
    }

    func confirmClearSlot() {
        guard let slot = clearingSlot else { return }
        clearingSlot = nil
        do {
            try store.clearSlot(slot)
        } catch {
            report(error, doing: "clear Slot \(slot)")
            return
        }
        guard slot == currentSlot else { return }
        selected = nil
        marked = []
        hovered = nil
        loadComment()
        loadImages()
    }

    func cancelClearSlot() {
        clearingSlot = nil
    }

    func editShot() {
        guard let id = selectedShot, let screen else { return }
        writeComment()
        let local = PaletteLayout.largeImageFrame(showingBanner: hasHotkeyConflict)
        let card = local.offsetBy(dx: panelFrame.minX, dy: panelFrame.minY)
        let shot = image.map {
            PaletteLayout.fitted(CGSize(width: $0.width, height: $0.height), in: card)
        } ?? card
        close()
        onOpenEditor?(id, EditorHandover(screen: screen, card: card, shot: shot))
    }

    func copyShot() {
        let ids = markedShots
        guard ids.count > 1 else {
            guard let id = ids.first ?? selectedShot else { return }
            copy(id)
            return
        }
        let slot = currentSlot
        performCopy(.marked(ids.count), doing: "copy \(ids.count) marked Shots") {
            try await self.store.copyShots(ids, ofSlot: slot)
        }
    }

    func copy(_ id: Shot.ID) {
        performCopy(.image, doing: "copy Shot \(id.uuidString)") { try await self.store.copy(id) }
    }

    func copyImage(_ id: Shot.ID) {
        performCopy(.image, doing: "copy the image of Shot \(id.uuidString)") {
            try await self.store.copyImage(id)
        }
    }

    func copyComment(_ id: Shot.ID) {
        guard canCopyComment(id) else { return }
        performCopy(.comment, doing: "copy the Comment of Shot \(id.uuidString)") {
            try await self.store.copyComment(id)
        }
    }

    /// The codes the Shot showed when the palette last read them.
    func qrPayloads(_ id: Shot.ID) -> [QRPayload] {
        qr[id] ?? []
    }

    /// The code's link opens in the browser; its text goes to the pasteboard. Either way the
    /// palette closes, as every palette copy does.
    func useQR(_ payload: QRPayload) {
        guard isOpen else { return }
        let screen = self.screen
        close()
        QRAction.perform(payload, store: store, stage: stage, on: screen)
    }

    func canCopyComment(_ id: Shot.ID) -> Bool {
        store.canCopyComment(id)
    }

    func canCopySlotComments(_ slot: Int) -> Bool {
        store.canCopySlotComments(slot)
    }

    func hasShots(_ slot: Int) -> Bool {
        store.canCopySlot(slot)
    }

    func moveShot(_ id: Shot.ID, to slot: Int) {
        guard slot != slotHolding(id) else { return }
        writeComment()
        marked.remove(id)
        Task { await store.moveShot(id, to: slot) }
    }

    func slotHolding(_ id: Shot.ID) -> Int? {
        store.library.slots.firstIndex { $0.shots.contains(id) }.map { $0 + 1 }
    }

    func copySlot() {
        copySlot(currentSlot)
    }

    func copySlot(_ slot: Int) {
        guard hasShots(slot) else { return }
        performCopy(.slot(shotCount(in: slot)), doing: "copy Slot \(slot)") {
            try await self.store.copySlot(slot)
        }
    }

    func copySlotComments(_ slot: Int) {
        guard canCopySlotComments(slot) else { return }
        performCopy(.slotComments, doing: "copy the Comments of Slot \(slot)") {
            try await self.store.copySlotComments(slot)
        }
    }

    private func performCopy(
        _ target: CopyTarget,
        doing action: String,
        _ work: @escaping () async throws -> Void
    ) {
        writeComment()
        let screen = self.screen
        Task {
            do {
                try await work()
            } catch {
                report(error, doing: action)
                stage.showCopyNotice(target.notice(didCopy: false), on: screen)
                return
            }
            stage.showCopyNotice(target.notice(didCopy: true), on: screen)
        }
        close()
    }

    func openSettings() {
        close()
        SettingsWindow.open?()
    }

    func toggleKeyHints() {
        isShowingKeyHints.toggle()
    }

    var isDraggingShot: Bool { draggingShot != nil }

    func shotDragFiles(_ ids: [Shot.ID]) -> [ShotDragFile] {
        guard let id = ids.first else { return [] }
        draggingShot = id
        dragNumber += 1
        dragCopies.start(drag: dragNumber)
        let number = dragNumber
        writeComment()
        return ids.map { id in
            ShotDragFile(id: id) { [weak self] in
                guard let self else { throw PaletteDragError.noFile }
                return try await self.shotFile(id, drag: number)
            }
        }
    }

    private func shotFile(_ id: Shot.ID, drag number: Int) async throws -> URL {
        let files = try await dragCopies.files(of: .shot(id), drag: number) {
            try await self.store.copyFiles(for: id)
        }
        guard let file = files.first else { throw PaletteDragError.noFile }
        return file
    }

    func slotDragFiles(_ slot: Int) -> [SlotDragFile] {
        guard store.library.slots.indices.contains(slot - 1) else { return [] }
        writeComment()
        let ordered = store.library.slots[slot - 1].shots
        dragNumber += 1
        dragCopies.start(drag: dragNumber)
        let number = dragNumber
        return ordered.indices.map { index in
            SlotDragFile(id: index + 1, slot: slot) { [weak self] in
                guard let self else { throw PaletteDragError.noFile }
                return try await self.slotFile(slot, position: index + 1, drag: number)
            }
        }
    }

    private func slotFile(_ slot: Int, position: Int, drag number: Int) async throws -> URL {
        let files = try await dragCopies.files(of: .slot(slot), drag: number) {
            try await self.store.copyFiles(forSlot: slot)
        }
        guard files.indices.contains(position - 1) else { throw PaletteDragError.noFile }
        return files[position - 1]
    }

    func dropTarget(at point: CGPoint) -> PaletteDropSpot? {
        guard let id = draggingShot, let slot = slotHolding(id) else { return nil }
        return PaletteLayout.dropSpot(
            at: point,
            stack: stack,
            selected: selectedIndex,
            count: shots.count,
            draggedSlot: slot,
            showingBanner: hasHotkeyConflict
        )
    }

    func setDropTarget(_ spot: PaletteDropSpot?) {
        guard spot != dropTarget else { return }
        dropTarget = spot
    }

    // A Shot dragged out of a card reaches no drop delegate of the panel — the panel is its own
    // drag's source, and macOS 26 delivers an in-app drag to the session, not to the drop — so
    // the session decides where it lands.
    func dragSessionUpdated(_ session: DragSession) {
        switch session.phase {
        case .active: setDropTarget(pointerDropTarget())
        case .ended: land()
        default: break
        }
    }

    private func land() {
        defer { endDrag() }
        // The session's operation does not say whether the drag was a drop or a cancel: a Shot
        // dropped back into the panel reports a cancel too. What ended the session does — `Esc`
        // under the key, a drop under the mouse up — and the pointer says whose drop it was.
        // Verified on macOS 27.0.1: re-check the ending event and the pointer after an OS update.
        let isEscaped = NSApp.currentEvent?.type == .keyDown
        let isInside = isPointerInsidePanel
        let didAnotherAppTakeIt = !isEscaped && !isInside
        endDragCopies(delivering: didAnotherAppTakeIt)
        guard let id = draggingShot, isInside, !isEscaped, let target = dropTarget else { return }
        switch target {
        case .chip(let slot): moveShot(id, to: slot)
        case .stack(let index): reorderShot(id, to: index)
        }
    }

    private var isPointerInsidePanel: Bool {
        screen.map { panelFrame.contains(Self.stagePoint(NSEvent.mouseLocation, on: $0)) } ?? false
    }

    private func endDragCopies(delivering: Bool) {
        dragCopies.end(drag: dragNumber, kept: delivering)
    }

    private func pointerDropTarget() -> PaletteDropSpot? {
        guard let screen else { return nil }
        let stage = Self.stagePoint(NSEvent.mouseLocation, on: screen)
        return dropTarget(at: panelPoint(stage))
    }

    private func panelPoint(_ stagePoint: CGPoint) -> CGPoint {
        CGPoint(x: stagePoint.x - panelFrame.minX, y: stagePoint.y - panelFrame.minY)
    }

    private func reorderShot(_ id: Shot.ID, to index: Int) {
        guard let from = shots.firstIndex(of: id) else { return }
        select(at: from)
        Task { await store.reorderShot(id, to: index) }
    }

    private func endDrag() {
        draggingShot = nil
        dropTarget = nil
    }

    func focusComment() {
        guard hasShot else { return }
        isCommentFocused = true
    }

    func leaveComment() {
        writeComment()
        isCommentFocused = false
    }

    func setCommentFocused(_ focused: Bool) {
        guard focused != isCommentFocused else { return }
        isCommentFocused = focused
        if !focused { writeComment() }
    }

    func setComment(_ text: String) {
        guard commentShot != nil, text != comment else { return }
        comment = text
        commentWrite?.cancel()
        commentWrite = Task { @MainActor in
            try? await Task.sleep(for: Self.commentWriteDelay)
            guard !Task.isCancelled else { return }
            writeComment()
        }
    }

    private func writeComment() {
        commentWrite?.cancel()
        commentWrite = nil
        guard let id = commentShot, var shot = store.shots[id], shot.comment != comment else { return }
        shot.comment = comment
        store.updateShot(shot)
    }

    private func loadComment() {
        writeComment()
        commentShot = selectedShot
        comment = commentShot.flatMap { store.shots[$0]?.comment } ?? ""
    }

    private func startPolling() {
        stopPolling()
        let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in
            // The run loop runs this on the main thread, which is where the poll belongs.
            MainActor.assumeIsolated { self?.tick() }
        }
        // Common modes, so the poll keeps reading while a scroll is being tracked.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard isOpen, let screen else { return }
        let point = Self.stagePoint(NSEvent.mouseLocation, on: screen)
        let isInside = panelFrame.contains(point)
        if isInside != takesMouse {
            takesMouse = isInside
            stage.takeMouse(isInside, on: screen, owner: owner)
        }
        let hovered = isInside ? hoverDistance(at: point) : nil
        if hovered != self.hovered { self.hovered = hovered }
    }

    private func hoverDistance(at stagePoint: CGPoint) -> Int? {
        let point = CGPoint(x: stagePoint.x - panelFrame.minX, y: stagePoint.y - panelFrame.minY)
        let index = selectedIndex
        return stack.distance(at: point, above: index, below: shots.count - index - 1)
    }

    private static func stagePoint(_ point: CGPoint, on screen: NSScreen) -> CGPoint {
        CGPoint(x: point.x - screen.frame.minX, y: screen.frame.maxY - point.y)
    }

    private var panelScreenFrame: CGRect {
        guard let screen else { return .zero }
        return CGRect(
            x: screen.frame.minX + panelFrame.minX,
            y: screen.frame.maxY - panelFrame.maxY,
            width: panelFrame.width,
            height: panelFrame.height
        )
    }

    private func startMonitors() {
        // The panel takes the mouse only over itself, so a click outside is another app's: a global
        // monitor sees it without asking for mouse permission. The one click of Slots' own that
        // reaches it is on the Menu bar icon, whose own action toggles the palette.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let closes = PaletteLayout.clickCloses(
                    at: NSEvent.mouseLocation,
                    panel: self.panelScreenFrame,
                    icon: self.menuBarIconFrame?()
                )
                if closes { self.close() }
            }
        }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            let handled = MainActor.assumeIsolated { self.handleScroll(event) }
            return handled ? nil : event
        }
    }

    private func stopMonitors() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        clickMonitor = nil
        scrollMonitor = nil
    }

    private func handleScroll(_ event: NSEvent) -> Bool {
        guard isOpen, let screen else { return false }
        let point = Self.stagePoint(NSEvent.mouseLocation, on: screen)
        let local = CGPoint(x: point.x - panelFrame.minX, y: point.y - panelFrame.minY)
        guard PaletteLayout.stackFrame(showingBanner: hasHotkeyConflict).contains(local) else {
            return false
        }
        let steps = scrolling.selectionSteps(
            deltaY: event.scrollingDeltaY,
            precise: event.hasPreciseScrollingDeltas
        )
        if steps != 0 { step(steps) }
        return true
    }

    private func trackShots() {
        shotsGeneration += 1
        observeShots(generation: shotsGeneration)
    }

    private func observeShots(generation: Int) {
        withObservationTracking {
            _ = shots
        } onChange: { [weak self] in
            // Fires before the write lands; re-reading on the next main-actor turn sees it.
            Task { @MainActor in
                guard let self, self.isOpen, generation == self.shotsGeneration else { return }
                self.loadComment()
                self.loadImages()
                self.loadQRCodes()
                self.observeShots(generation: generation)
            }
        }
    }

    private func loadImages() {
        let shots = shots
        let index = selectedIndex
        let visible = stack.cards(selected: index, count: shots.count).map { shots[$0.index] }
        for id in visible where thumbnails[id] == nil {
            Task {
                do {
                    let thumbnail = try await store.thumbnail(for: id, maxPixelSize: Self.thumbnailPixels)
                    guard isOpen else { return }
                    thumbnails[id] = thumbnail
                } catch {
                    report(error, doing: "show Shot \(id.uuidString) in the stack")
                }
            }
        }

        loadGeneration += 1
        let generation = loadGeneration
        image = nil
        guard let id = selectedShot else { return }
        Task {
            do {
                let large = try await store.thumbnail(for: id, maxPixelSize: Self.largePixels)
                guard generation == loadGeneration, isOpen else { return }
                image = large
            } catch {
                report(error, doing: "show Shot \(id.uuidString)")
            }
        }
    }

    /// Reads the QR codes of the Shots in the shown Slot, off the main thread, so the Shot menu can
    /// offer them. The Store keeps what it read; a read the palette replaced is dropped.
    private func loadQRCodes() {
        qrGeneration += 1
        let generation = qrGeneration
        let shots = shots
        qr = qr.filter { shots.contains($0.key) }
        for id in shots {
            Task {
                do {
                    let payloads = try await store.qrPayloads(for: id)
                    guard generation == qrGeneration, isOpen else { return }
                    qr[id] = payloads
                } catch {
                    // A Shot deleted or replaced while the read ran is not worth reporting.
                    guard generation == qrGeneration, isOpen else { return }
                    report(error, doing: "read the QR codes in Shot \(id.uuidString)")
                }
            }
        }
    }

    private func report(_ error: any Error, doing action: String) {
        FileHandle.standardError.write(Data("Slots could not \(action): \(error)\n".utf8))
    }
}

extension PaletteScreen {
    init(_ screen: NSScreen) {
        self.init(frame: screen.frame, visible: screen.visibleFrame)
    }
}
