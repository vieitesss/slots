import AppKit
import Carbon.HIToolbox
import Observation
import SlotsKit
import SwiftUI

/// The palette: the glass panel that browses the Slots' Shots and shows one large enough to
/// check before it is copied (spec 24, Palette).
///
/// It is a stage surface like the Preview and the editor: one panel on one screen, the owner of
/// the keys while it is up, and gone when another surface takes the stage. It opens with no text
/// focus, so `1`–`5` and `↑↓` work at once (spec 24, story 92).
///
/// The panel's own rules — where it sits, the stack's geometry, what one scroll does — are in
/// `PaletteLayout`, and are checked without AppKit. This type is the part that needs the store,
/// the stage, and the pointer.
@MainActor
@Observable
final class Palette {
    /// How big the stack's cards and the large view are loaded, in pixels: the card is 172 pt
    /// wide, and the large view 428 pt, at 2× and a little over.
    private static let thumbnailPixels = 400
    private static let largePixels = 1200
    /// How often the pointer is read: the panel takes the mouse over itself, and the card under
    /// the pointer comes forward.
    private static let tick: TimeInterval = 1 / 30

    /// What the palette shows, which is the Current Slot: viewing a Slot makes it current
    /// (spec 24, story 86), so the two are one value and the Menu bar icon follows.
    var currentSlot: Int { store.library.currentSlot }

    /// The viewed Slot's Shots, in order.
    var shots: [Shot.ID] { store.library.slots[currentSlot - 1].shots }

    private(set) var isOpen = false
    /// The screen the panel draws on: the pointer's for the Hotkey, the clicked menu bar's for a
    /// click.
    /// Which screen the panel draws on: the pointer's for the Hotkey, the clicked menu bar's for a
    /// click.
    private(set) var screen: NSScreen?
    /// The Shot the large view shows, while one is chosen; nil until then, and whenever the
    /// viewed Slot has no Shots.
    private(set) var selected: Shot.ID?
    /// The Shots marked in the stack: `⌘`-click or `Space` marks one, and Copy copies just these
    /// (spec 24, Palette, marks). They are the viewed Slot's, so another Slot, a clear of it, or
    /// a close leaves them behind.
    private(set) var marked: Set<Shot.ID> = []
    /// The stack's cards, by Shot.
    private(set) var thumbnails: [Shot.ID: CGImage] = [:]
    /// The large view's image, from the Shot's flattened one.
    private(set) var image: CGImage?
    /// The card the pointer is over, as a distance from the selection. Hover is read against
    /// the resting stack, so it never chases a card it just brought forward.
    private(set) var hovered: Int?
    /// The Comment field's text for the Shot it edits, and whether it has the keys. The panel
    /// opens with no text focus, so its single-key shortcuts work at once (spec 24, story 92).
    private(set) var comment = ""
    var isCommentFocused = false
    /// Whether the key hints overlay is up (spec 24, story 101).
    private(set) var isShowingKeyHints = false
    /// The Shot a delete left undoable, while its toast is up. Its folder stays until the toast
    /// ends, a new delete replaces it, or the panel closes (spec 24, stories 98 and Undo).
    private(set) var deletedForUndo: Shot.ID?
    /// The Slot whose chip holds the rename field, and what is being typed into it (spec 24,
    /// story 99). The name is `nil` for the default "Slot N", so an empty draft saves that.
    private(set) var renamingSlot: Int?
    private(set) var renameDraft = ""
    /// The Slot whose Clear Slot confirmation is up (spec 24, story 100).
    private(set) var clearingSlot: Int?
    /// The Shot a drag started in the panel is carrying, and the place a drag hanging over the
    /// panel would land on. A drag the panel started is a Shot it already knows, so its own drops
    /// need no pasteboard type of its own (spec 24, stories 96–97, 121).
    private(set) var draggingShot: Shot.ID?
    private(set) var dropTarget: PaletteDropSpot?
    /// The Copies the panel's own drags rendered, by drag. A drag's file is rendered when a drop
    /// asks for one, which can be after the drag itself has ended, so each drag's Copy waits for
    /// that drag's verdict: a drag another app took keeps it, and one that ended inside the panel,
    /// or was cancelled, throws it away, so a Shot dropped back into the panel writes nothing
    /// (spec 24, Drag-out).
    private var dragCopies: [Int: DragCopy] = [:]
    /// The drag in flight, which names the Copy it renders.
    private var dragNumber = 0

    private struct DragCopy {
        /// The files this drag has rendered, by Shot: macOS reads a drag's file more than once,
        /// and every read after the first is given what the drag already rendered.
        var files: [Shot.ID: URL] = [:]
        /// Whether another app took the drag's frame, which keeps the Copy it rendered.
        var delivered = false
        /// Whether the drag is over, which is when its Copy can be settled.
        var ended = false
    }
    /// What `↩` hands the editor.
    var onOpenEditor: ((Shot.ID, EditorHandover) -> Void)?

    /// How long typing pauses before the Comment reaches the Store, the editor's own delay.
    private static let commentWriteDelay = Duration.milliseconds(300)
    /// How long the toast holds a deleted Shot before its folder goes.
    private static let deleteUndoWindow = Duration.seconds(5)

    private let store: Store
    private let stage: Stage
    private let hotkeys: Hotkeys
    /// The Shot the Comment field's text belongs to, which is the one the write lands on.
    private var commentShot: Shot.ID?
    /// The pending Comment write, which saves as the typing pauses.
    private var commentWrite: Task<Void, Never>?
    /// The toast's countdown, which finalises the delete it holds when it runs out.
    private var deleteUndoTimer: Task<Void, Never>?
    /// The Menu bar icon's rect in AppKit's screen space. A click there is Slots' own — the icon
    /// toggles the palette — so it is not the outside click that closes it (spec 24, story 82).
    var menuBarIconFrame: (() -> CGRect?)?
    /// The palette's claim on the stage. Another surface taking the stage closes it.
    private let owner = Stage.Owner()
    private var timer: Timer?
    /// Whether the stage is taking clicks for the panel, which is only while the pointer is over
    /// it: everywhere else the click reaches the app underneath (ADR 0006).
    private var takesMouse = false
    private var scrolling = PaletteScrolling()
    private var clickMonitor: Any?
    private var scrollMonitor: Any?
    /// Which large-view load is the newest: one that arrives after a newer one is dropped.
    private var loadGeneration = 0
    /// Which watch for Shots filed while the panel is open is the current one.
    private var shotsGeneration = 0
    /// The files one chip's drag has rendered, made once for the drag and shared by every file it
    /// carries: a drop that reads all of them must not render the Slot once per file.
    private var slotCopies: [Int: Task<[URL], any Error>] = [:]

    init(store: Store, stage: Stage, hotkeys: Hotkeys = .shared) {
        self.store = store
        self.stage = stage
        self.hotkeys = hotkeys
        owner.onEvicted = { [weak self] in self?.evicted() }
    }

    // MARK: - What the panel draws

    /// A Slot's name, or "Slot N" for one never renamed.
    func slotLabel(_ slotNumber: Int) -> String {
        store.library.slots[slotNumber - 1].name ?? "Slot \(slotNumber)"
    }

    /// How many Shots a Slot holds, which is what Clear Slot names and what switches it on.
    func shotCount(in slotNumber: Int) -> Int {
        store.library.slots[slotNumber - 1].shots.count
    }

    /// Whether a chip holds the rename field.
    var isRenaming: Bool { renamingSlot != nil }

    /// Whether Clear Slot is waiting for its answer.
    var isConfirmingClear: Bool { clearingSlot != nil }

    /// What the Clear Slot confirmation asks, naming the count and the Slot (spec 24, story 100).
    /// An unnamed Slot is named the way its chip names it, "Slot N".
    var clearSlotQuestion: String {
        let slot = clearingSlot ?? currentSlot
        let count = shotCount(in: slot)
        return "Clear \(count) Shot\(count == 1 ? "" : "s") from '\(slotLabel(slot))'?"
    }

    /// The Shot the large view shows: the chosen one while it is still in the viewed Slot, and
    /// the Slot's first otherwise, so a Slot change or a new capture always leaves a Shot chosen.
    var selectedShot: Shot.ID? {
        let shots = shots
        guard let selected, shots.contains(selected) else { return shots.first }
        return selected
    }

    /// How far the selected Shot is from the start of the Slot.
    var selectedIndex: Int {
        let shots = shots
        guard let id = selectedShot, let index = shots.firstIndex(of: id) else { return 0 }
        return index
    }

    /// The marked Shots, in the Slot's order: a copy of the marks comes as the Slot does, not as
    /// the marks were made.
    var markedShots: [Shot.ID] { shots.filter(marked.contains) }

    /// How many Shots are marked, which the footer's Copy names.
    var markedCount: Int { markedShots.count }

    /// The Capture Hotkey as the recorder prints it, which the empty Slot names.
    var captureBinding: String { hotkeys.settings.capture.display }

    /// Whether the large view has a Shot to show, which decides Copy, Edit and the Comment.
    var hasShot: Bool { selectedShot != nil }

    /// The panel's frame in the stage's coordinates: the screen's top-left corner is (0, 0) and
    /// y grows down. It follows the Hotkey banner, whose row it makes room for.
    var panelFrame: CGRect {
        guard let screen else { return .zero }
        return PaletteLayout.panelFrame(on: PaletteScreen(screen), showingBanner: hasHotkeyConflict)
    }

    /// The panel's size, a row taller while the banner shows.
    var panelSize: CGSize { PaletteLayout.size(showingBanner: hasHotkeyConflict) }

    /// Whether another app holds one of the Hotkeys, which is what the banner is for: a Hotkey
    /// that never fires must not fail silently (spec 24, story 105).
    var hasHotkeyConflict: Bool {
        hotkeys.capture == .inUseByAnotherApp || hotkeys.openPalette == .inUseByAnotherApp
    }

    /// What the banner says: the Hotkeys another app holds, by name and by their binding.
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

    /// What the panel's keys turn on: whether the Comment is being typed in, whether a chip holds
    /// the rename field or the confirmation is up, what the viewed Slot holds, and whether Shots
    /// are marked.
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

    /// The stack's cards for the current selection: the geometry every card is placed by, and
    /// the one its hover band is read from, centred where the Hotkey banner leaves its column.
    var stack: PaletteStack { PaletteStack(showingBanner: hasHotkeyConflict) }

    // MARK: - Opening and closing

    /// The Hotkey's and the Menu bar icon's one entry point: it opens the palette, and a second
    /// press closes it (spec 24, story 82).
    func toggle(on screen: NSScreen?) {
        if isOpen {
            close()
        } else {
            open(on: screen)
        }
    }

    /// Opens the panel on `screen`, centred on what the menu bar and the Dock leave visible.
    ///
    /// It opens with no text focus and no hints overlay, so its single-key shortcuts work at
    /// once (spec 24, story 92). A capture or an editor still on the stage is evicted by taking
    /// it, which is how a running capture ends first and the editor acts as Done (spec 24,
    /// story 103).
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
        trackShots()
    }

    /// `Esc` and a click outside: the panel goes and the keys go back to the app in front.
    func close() {
        guard isOpen else { return }
        reset()
        // The Comment reset landed goes to disk now: a close is the last moment Slots is sure to
        // run, and the Store's own write is only debounced (spec 24, story 150).
        Task {
            do {
                try await store.flush()
            } catch {
                report(error, doing: "write the Shot on close")
            }
        }
        stage.clear(owner)
    }

    /// Another surface took the stage — the editor the palette does not open beside — so the
    /// palette ends without emptying what replaced it.
    private func evicted() {
        reset()
    }

    /// Puts the palette back to closed, with no timer, monitor, or pointer state left running.
    ///
    /// A Comment still being typed lands first: closing the panel must not cost what was typed
    /// (spec 24, story 91). The delete the toast was still holding is finalised here: closing the
    /// panel is the end of its undo (spec 24, Undo).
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
        image = nil
        scrolling = PaletteScrolling()
        loadGeneration += 1
        shotsGeneration += 1
    }

    // MARK: - The keys

    /// The panel's keys, and what each one does given the Comment's focus and what the viewed
    /// Slot holds: `PaletteKeyRules` owns that decision, and this reads it and acts.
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
        // The key is not the palette's: it goes where it would have gone, which is the Comment
        // field's own while it is being typed in.
        case .none: return false
        }
        return true
    }

    /// What one key press is to the palette, or nil when it is not the palette's at all.
    ///
    /// `⌘Z` is the palette's own while nothing is being typed in: it brings back the Shot the
    /// toast holds (spec 24, story 98). While the Comment or a name is being typed in, the
    /// palette hands it on, and it is the field's undo, which is what `PaletteKeyRules` decides.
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
            // `⇧↩` is the Comment field's own new line, so the palette leaves it alone.
            return flags.contains(.shift) ? nil : .edit
        case kVK_UpArrow:
            return command ? .reorder(-1) : .previous
        case kVK_DownArrow:
            return command ? .reorder(1) : .next
        case kVK_Delete, kVK_ForwardDelete:
            return command ? nil : .delete
        case kVK_ANSI_Z:
            // Only plain `⌘Z` undoes: `⌘⇧Z` is no key of the palette's (spec 24, story 98).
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

    /// `1`–`5`, and a click on a Slot's chip: the Slot is viewed, which makes it current.
    ///
    /// A Comment still being typed is left first, landing on the Shot it was typed for: another
    /// Slot is another Shot's Comment, and the panel's own keys come back with it.
    func viewSlot(_ slotNumber: Int) {
        guard (1...Library.slotCount).contains(slotNumber), slotNumber != currentSlot else { return }
        leaveComment()
        // The marks are the viewed Slot's Shots: another Slot's are not them.
        marked = []
        hovered = nil
        scrolling = PaletteScrolling()
        Task {
            // The Slot is the one it was until the other one is there: the Shots and the
            // selection land together, so the stack swaps its cards instead of drawing the old
            // Slot's around a selection that has already left it.
            await store.viewSlot(slotNumber)
            selected = nil
            loadComment()
            loadImages()
        }
    }

    /// A click on a card in the stack: a single click selects, and nothing else (spec 24,
    /// story 93).
    func selectCard(at distance: Int) {
        select(at: selectedIndex + distance)
    }

    // MARK: - Marks

    /// `Space`: the selected Shot's mark goes on, or comes off (spec 24, Palette, marks).
    func toggleSelectedMark() {
        guard let id = selectedShot else { return }
        toggleMark(id)
    }

    /// A `⌘`-click on a card: that Shot's mark goes on, or comes off, and the selection stays
    /// where it was (spec 24, Palette, marks).
    func toggleMark(at distance: Int) {
        let shots = shots
        let index = selectedIndex + distance
        guard shots.indices.contains(index) else { return }
        toggleMark(shots[index])
    }

    /// `Esc` with marks on the stack: the marks go and the panel stays. A second `Esc` closes it.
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

    /// Moves the selection one Shot towards the start or the end of the Slot, and stops at the
    /// ends.
    private func step(_ delta: Int) {
        select(at: selectedIndex + delta)
    }

    private func select(at index: Int) {
        let shots = shots
        guard shots.indices.contains(index) else { return }
        // A click or a scroll can move the large view while the Comment is being typed in: the
        // text is that Shot's, so it lands there and the field is left (spec 24, story 91).
        leaveComment()
        selected = shots[index]
        // The next tick reads the pointer again; until then no card is brought forward.
        hovered = nil
        loadComment()
        loadImages()
    }

    // MARK: - Slot management

    /// `⌘↑` and `⌘↓`: the selected Shot moves one place within its Slot, and the selection goes
    /// with it, because it is the Shot that is chosen and not its position (spec 24, story 96).
    private func reorderSelected(by step: Int) {
        guard let id = selectedShot else { return }
        // Chosen before the move: right after opening or a Slot switch the Shot is only the
        // first-one fallback, and left unpinned the selection would stay behind on the Shot
        // that takes its place.
        selected = id
        Task { await store.reorderShot(id, by: step) }
    }

    /// `⌫`: the selected Shot goes with no dialog, and the toast holds it (spec 24, story 98).
    private func deleteSelectedShot() {
        guard let id = selectedShot else { return }
        deleteShot(id)
    }

    /// Deletes one Shot, from `⌫` or its right-click menu. The Shot that takes its place is
    /// selected, so the stack stays where the eye is; the toast holds the folder.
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

    /// The toast's Undo, and `⌘Z`: the Shot comes back where it was and is selected, so the
    /// panel is looking at what was brought back (spec 24, Undo).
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

    /// Holds a deleted Shot for the toast's five seconds. A delete still held is finalised first:
    /// one toast, one undo (spec 24, Undo).
    private func startDeleteUndo(for id: Shot.ID) {
        finalizeDeleteUndo()
        deletedForUndo = id
        deleteUndoTimer = Task { @MainActor in
            try? await Task.sleep(for: Self.deleteUndoWindow)
            guard !Task.isCancelled else { return }
            finalizeDeleteUndo()
        }
    }

    /// The toast is over, or the panel closed: the undo goes with it and the folder goes too.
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

    /// The toast goes without finalising: an undo is already on its way.
    private func dropDeleteUndo() {
        deleteUndoTimer?.cancel()
        deleteUndoTimer = nil
        deletedForUndo = nil
    }

    /// `⌘R`, and the chip menu's Rename: the viewed Slot is renamed in place on its chip
    /// (spec 24, story 99).
    func renameViewedSlot() {
        startRename(currentSlot)
    }

    /// The chip's field is pointed at what the Slot's name holds; an unnamed Slot starts empty,
    /// which is the same value.
    func startRename(_ slot: Int) {
        guard renamingSlot == nil else { return }
        leaveComment()
        renamingSlot = slot
        renameDraft = store.library.slots[slot - 1].name ?? ""
    }

    /// The name as the field has it, until `↩` saves it.
    func setRenameDraft(_ text: String) {
        guard renamingSlot != nil else { return }
        renameDraft = text
    }

    /// `↩`: the name is kept. An empty or blank draft saves no name at all, which is the
    /// default "Slot N" (spec 24, story 99).
    func commitRename() {
        guard let slot = renamingSlot else { return }
        let name = renameDraft
        renamingSlot = nil
        renameDraft = ""
        Task { await store.renameSlot(slot, to: name) }
    }

    /// `Esc`: the Slot keeps the name it had.
    func cancelRename() {
        renamingSlot = nil
        renameDraft = ""
    }

    /// Clear Slot, from the chip's menu: it asks first, naming the count and the Slot, and an
    /// empty Slot has nothing to clear and never asks (spec 24, story 100).
    func requestClearSlot(_ slot: Int) {
        guard shotCount(in: slot) > 0 else { return }
        leaveComment()
        clearingSlot = slot
    }

    /// The confirmation's Clear: the Slot's Shots and their folders go, and its name goes back to
    /// the default (spec 24, story 100).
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

    /// The confirmation's Cancel, and `Esc`.
    func cancelClearSlot() {
        clearingSlot = nil
    }

    // MARK: - The Shot's actions

    /// `↩`, and the footer's Edit: the Shot opens in the editor, and the panel closes first so
    /// one Shot is never in two places (spec 24, stories 93 and 103).
    ///
    /// The write still in flight lands before the handover, and the editor's flight starts from
    /// the large view's rect, which is where the Shot was being looked at.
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

    /// `⌘C`, and the footer's Copy: the marked Shots when any are marked, else the selected Shot
    /// as the panel shows it, with the Comment still being typed already on the Shot (spec 24,
    /// stories 94, Palette, marks). The panel closes with it.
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

    /// Copy, from the Shot's menu: the flattened image and its Comment band. The panel closes
    /// with it, as it does for every copy (spec 24, story 43).
    func copy(_ id: Shot.ID) {
        performCopy(.image, doing: "copy Shot \(id.uuidString)") { try await self.store.copy(id) }
    }

    /// Copy Image, from the Shot's menu: the flattened image with no band (spec 24, story 108).
    /// The panel closes with it.
    func copyImage(_ id: Shot.ID) {
        performCopy(.image, doing: "copy the image of Shot \(id.uuidString)") {
            try await self.store.copyImage(id)
        }
    }

    /// Copy Comment, from the Shot's menu: the Comment as plain text (spec 24, story 109). The
    /// panel closes with it.
    func copyComment(_ id: Shot.ID) {
        guard canCopyComment(id) else { return }
        performCopy(.comment, doing: "copy the Comment of Shot \(id.uuidString)") {
            try await self.store.copyComment(id)
        }
    }

    /// Whether a Shot has a Comment, so its Copy Comment is offered (spec 24, story 109).
    func canCopyComment(_ id: Shot.ID) -> Bool {
        store.canCopyComment(id)
    }

    /// Whether a Slot has any Comment, so its Copy Slot Comments is offered (spec 24, story 111).
    func canCopySlotComments(_ slot: Int) -> Bool {
        store.canCopySlotComments(slot)
    }

    /// Whether a Slot holds a Shot, so its copy actions are offered (spec 24, story 113).
    func hasShots(_ slot: Int) -> Bool {
        store.canCopySlot(slot)
    }

    /// Move to…: the Shot goes to the top of another Slot, which does not become the viewed one.
    /// It leaves the marks with its Slot.
    func moveShot(_ id: Shot.ID, to slot: Int) {
        guard slot != slotHolding(id) else { return }
        writeComment()
        marked.remove(id)
        Task { await store.moveShot(id, to: slot) }
    }

    /// The number of the Slot a Shot sits in, 1 through 5.
    func slotHolding(_ id: Shot.ID) -> Int? {
        store.library.slots.firstIndex { $0.shots.contains(id) }.map { $0 + 1 }
    }

    /// `⌘⇧C`: the whole viewed Slot, one file per Shot, and nothing at all from an empty one. The
    /// panel closes with it.
    func copySlot() {
        copySlot(currentSlot)
    }

    /// Copy Slot, from the chip's menu (spec 24, story 110). The panel closes with it.
    func copySlot(_ slot: Int) {
        guard hasShots(slot) else { return }
        performCopy(.slot(shotCount(in: slot)), doing: "copy Slot \(slot)") {
            try await self.store.copySlot(slot)
        }
    }

    /// Copy Slot Comments, from the chip's menu (spec 24, story 111). The panel closes with it.
    func copySlotComments(_ slot: Int) {
        guard canCopySlotComments(slot) else { return }
        performCopy(.slotComments, doing: "copy the Comments of Slot \(slot)") {
            try await self.store.copySlotComments(slot)
        }
    }

    /// Runs one copy the one way every copy goes: the Comment still being typed lands first, the
    /// Store's call runs, a failure is reported, either way the pill says what happened on the
    /// screen the palette was on, and the panel closes as the copy leaves (spec 24, Copy).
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

    /// `⌘,`, and the banner's Change…: the panel closes and Settings opens, where a Hotkey is
    /// rebound (spec 24, stories 104–105).
    func openSettings() {
        close()
        SettingsWindow.open?()
    }

    /// `?`: the key hints overlay, which lists every palette key (spec 24, story 101).
    func toggleKeyHints() {
        isShowingKeyHints.toggle()
    }

    // MARK: - Dragging

    /// Whether a drag in flight is one of the panel's own, which is the only kind its drops take.
    var isDraggingShot: Bool { draggingShot != nil }

    /// A Shot dragged out of Slots: the PNG Copy gives it, with its Comment band, as a file URL and
    /// as a PNG, which is the pair Copy puts on the pasteboard (spec 24, stories 106, 119, 121).
    ///
    /// Nothing is rendered here: the card names its Shot, and the file is read when a drop asks
    /// for one, so a drag that ends inside the panel writes nothing at all (spec 24, Drag-out).
    func shotDragFiles(_ ids: [Shot.ID]) -> [ShotDragFile] {
        guard let id = ids.first else { return [] }
        draggingShot = id
        // A new drag renders its own file, whatever the last one left behind.
        dragNumber += 1
        let number = dragNumber
        // A Copy still to come belongs to this drag or the one before it: older ones never came.
        dragCopies = dragCopies.filter { !$0.value.files.isEmpty || $0.key >= number - 2 }
        writeComment()
        return ids.map { id in
            ShotDragFile(id: id) { [weak self] in
                guard let self else { throw PaletteDragError.noFile }
                return try await self.shotFile(id, drag: number)
            }
        }
    }

    /// The file Copy renders for one Shot, made once for its drag: macOS reads a drag's file more
    /// than once, and every read after the first is given the file the drag already rendered.
    ///
    /// A file that is no longer there is rendered again, since a destination may move what it was
    /// handed and there would then be nothing left to hand over.
    private func shotFile(_ id: Shot.ID, drag number: Int) async throws -> URL {
        if let file = dragCopies[number]?.files[id], FileManager.default.fileExists(atPath: file.path) {
            return file
        }
        // The render this one replaces has nothing left to hand over, so its folder goes now.
        if let stale = dragCopies[number]?.files[id] { discard(stale) }
        guard let file = try await store.copyFiles(for: id).first else {
            throw PaletteDragError.noFile
        }
        dragCopies[number, default: DragCopy()].files[id] = file
        settleDragCopy(number)
        return file
    }

    /// A Slot's chip dragged out of Slots: one file per Shot, in Slot order, exactly what Copy Slot
    /// gives, and nothing at all from an empty Slot, whose chip never starts a drag
    /// (spec 24, stories 110, 113, 121).
    ///
    /// The files are rendered when a drop reads one of them, once for the whole drag.
    func slotDragFiles(_ slot: Int) -> [SlotDragFile] {
        guard store.library.slots.indices.contains(slot - 1) else { return [] }
        writeComment()
        let ordered = store.library.slots[slot - 1].shots
        // A new drag renders the Slot anew, whatever the last one left behind.
        slotCopies = [:]
        return ordered.indices.map { index in
            SlotDragFile(id: index + 1, slot: slot) { [weak self] in
                guard let self else { throw PaletteDragError.noFile }
                return try await self.slotFile(slot, position: index + 1)
            }
        }
    }

    /// The file Copy Slot renders for one Shot of the Slot, made once for the whole drag.
    private func slotFile(_ slot: Int, position: Int) async throws -> URL {
        let files = try await slotCopy(slot).value
        guard files.indices.contains(position - 1) else { throw PaletteDragError.noFile }
        return files[position - 1]
    }

    private func slotCopy(_ slot: Int) -> Task<[URL], any Error> {
        if let copy = slotCopies[slot] { return copy }
        let copy = Task { try await store.copyFiles(forSlot: slot) }
        slotCopies[slot] = copy
        return copy
    }

    /// What a drag hanging over `point` in the panel's coordinates would land on, while one of the
    /// panel's own Shots is being dragged (spec 24, stories 96–97).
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

    /// The chip under a drag draws as its target, and stops when the drag leaves it.
    func setDropTarget(_ spot: PaletteDropSpot?) {
        guard spot != dropTarget else { return }
        dropTarget = spot
    }

    /// One of the panel's drags moved through its session: where the Shot would land is read while
    /// the drag is in flight, and it lands when the session says the drag ended, which is the one
    /// end of the drag whichever way it ended (spec 24, stories 96–97).
    ///
    /// A Shot dragged out of a card reaches no drop delegate of the panel — the panel is its own
    /// drag's source, and macOS 26 delivers an in-app drag to the session, not to the drop — so the
    /// session decides, from the place the drag last said it would land.
    func dragSessionUpdated(_ session: DragSession) {
        switch session.phase {
        case .active: setDropTarget(pointerDropTarget())
        case .ended: land()
        default: break
        }
    }

    /// The drag ended: a Shot dropped over a chip or over the stack lands there, and one whose
    /// drag was cancelled lands nowhere, wherever the pointer was (spec 24, stories 96–97).
    ///
    /// The session's operation is not asked which of the two it was: a Shot dropped back into the
    /// panel reports a cancel too. What ended the session does instead — `Esc` cancels a drag and
    /// ends its session under the key, where a drop ends it under the mouse up — and where the
    /// pointer is says whether the drop was the panel's own or another app's.
    ///
    /// Verified on macOS 27.0.1: re-check the ending event and the pointer after an OS update.
    private func land() {
        defer { endDrag() }
        let isCancelled = NSApp.currentEvent?.type == .keyDown
        let isInside = isPointerInsidePanel
        // Only a drag whose frame went to another app is a copy out of the panel: a cancelled drag
        // and the panel's own drop are moves in the library, and leave no Copy behind.
        endDragCopies(kept: !isCancelled && !isInside)
        guard let id = draggingShot, isInside, !isCancelled, let target = dropTarget else { return }
        switch target {
        case .chip(let slot): moveShot(id, to: slot)
        case .stack(let index): reorderShot(id, to: index)
        }
    }

    /// Whether the pointer is over the panel, which is whether a drop is the panel's own.
    private var isPointerInsidePanel: Bool {
        screen.map { panelFrame.contains(Self.stagePoint(NSEvent.mouseLocation, on: $0)) } ?? false
    }

    /// The drag in flight is over, and whether another app took its frame: the two are recorded
    /// together because the Copies it rendered wait on both.
    private func endDragCopies(kept: Bool) {
        var copy = dragCopies[dragNumber, default: DragCopy()]
        copy.ended = true
        copy.delivered = kept
        dragCopies[dragNumber] = copy
        settleDragCopy(dragNumber)
    }

    /// A drag's Copy is settled once the drag has ended and the Copy it rendered is known, and is
    /// thrown away unless another app took the drag's frame (spec 24, Drag-out).
    private func settleDragCopy(_ number: Int) {
        guard let copy = dragCopies[number], copy.ended, !copy.files.isEmpty else { return }
        dragCopies[number] = nil
        if !copy.delivered { copy.files.values.forEach(discard) }
    }

    /// The Copy goes, folder and all, so nothing a Shot's drag does inside the panel is left in the
    /// Copies folder.
    private func discard(_ copy: URL) {
        try? FileManager.default.removeItem(at: copy.deletingLastPathComponent())
    }

    /// The chip or place a drag the panel started would land on, read where the pointer is, which is
    /// where the Shot goes when the drag ends.
    private func pointerDropTarget() -> PaletteDropSpot? {
        guard let screen else { return nil }
        let stage = Self.stagePoint(NSEvent.mouseLocation, on: screen)
        return dropTarget(at: panelPoint(stage))
    }

    /// A point in the stage's coordinates, in the panel's, which is what its rules are written in.
    private func panelPoint(_ stagePoint: CGPoint) -> CGPoint {
        CGPoint(x: stagePoint.x - panelFrame.minX, y: stagePoint.y - panelFrame.minY)
    }

    /// A dragged Shot lands at `index` in its Slot and is chosen there, so the stack and the large
    /// view stay on what was dragged (spec 24, story 96).
    private func reorderShot(_ id: Shot.ID, to index: Int) {
        guard let from = shots.firstIndex(of: id) else { return }
        select(at: from)
        Task { await store.reorderShot(id, to: index) }
    }

    /// The drag is over, landed or not: nothing is being carried and no chip is its target.
    private func endDrag() {
        draggingShot = nil
        dropTarget = nil
    }

    // MARK: - The Comment

    /// `Tab`, and a click in the field: the Comment takes the keys, and the panel's single-key
    /// shortcuts stand down until it gives them back.
    func focusComment() {
        guard hasShot else { return }
        isCommentFocused = true
    }

    /// `⌘↩`, `Tab`, and `Esc` while typing: the field keeps what was typed and the panel's keys
    /// come back. `Esc` here leaves the field rather than closing the panel.
    ///
    /// A change of what the large view shows — another Slot, or another Shot — leaves it the same
    /// way, so the panel's own keys work at once and what was typed stays on the Shot whose
    /// Comment it is (spec 24, story 91).
    func leaveComment() {
        writeComment()
        isCommentFocused = false
    }

    /// The field's focus, as the field reports it: leaving it puts the writing in flight on the
    /// Shot.
    func setCommentFocused(_ focused: Bool) {
        guard focused != isCommentFocused else { return }
        isCommentFocused = focused
        if !focused { writeComment() }
    }

    /// Sets the Comment from the field: the panel follows the text at once, and the Store a
    /// moment after typing stops, as the editor's Comment does (spec 24, story 91).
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

    /// Writes the Comment as it stands, so a Copy, the editor, or a close finds it on the Shot.
    private func writeComment() {
        commentWrite?.cancel()
        commentWrite = nil
        guard let id = commentShot, var shot = store.shots[id], shot.comment != comment else { return }
        shot.comment = comment
        store.updateShot(shot)
    }

    /// Points the field at the Shot the large view shows, with what that Shot's Comment holds. A
    /// write still pending for the Shot it was on lands first.
    private func loadComment() {
        writeComment()
        commentShot = selectedShot
        comment = commentShot.flatMap { store.shots[$0]?.comment } ?? ""
    }

    // MARK: - The pointer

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

    /// Hands the mouse to the panel, or back to the app underneath, and reads which card the
    /// pointer is over.
    private func tick() {
        guard isOpen, let screen else { return }
        let point = Self.stagePoint(NSEvent.mouseLocation, on: screen)
        let isInside = panelFrame.contains(point)
        if isInside != takesMouse {
            takesMouse = isInside
            stage.takeMouse(isInside, on: screen, owner: owner)
        }
        let hovered = isInside ? hoverDistance(at: point) : nil
        // Only a change is worth a redraw: the poll runs thirty times a second.
        if hovered != self.hovered { self.hovered = hovered }
    }

    /// The card a point in the stage's coordinates is over, as a distance from the selection.
    private func hoverDistance(at stagePoint: CGPoint) -> Int? {
        let point = CGPoint(x: stagePoint.x - panelFrame.minX, y: stagePoint.y - panelFrame.minY)
        let index = selectedIndex
        return stack.distance(at: point, above: index, below: shots.count - index - 1)
    }

    /// A point in AppKit's screen space, in the stage's coordinates.
    private static func stagePoint(_ point: CGPoint, on screen: NSScreen) -> CGPoint {
        CGPoint(x: point.x - screen.frame.minX, y: screen.frame.maxY - point.y)
    }

    /// The panel's frame in AppKit's screen space, which is where a click is read.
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
        // The panel takes the mouse only over itself, so a click outside is another app's: it is
        // seen through a global monitor, which needs no permission for mouse events. The one
        // click of Slots' own that reaches it is on the Menu bar icon, whose own action toggles
        // the palette, so it is left to that action (spec 24, story 82).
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
        // Scrolling over the stack moves the selection. The panel is the window under the
        // pointer, so its scroll arrives here first and is swallowed when the stack uses it.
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

    /// One wheel notch, or 24 pt of trackpad travel, moves the selection one Shot
    /// (spec 24, story 89). The scroll is the stack's only while the pointer is over its column.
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
        // The travel is the stack's even while it has not added up to a step yet, so it is not
        // left to scroll what is underneath.
        return true
    }

    // MARK: - Images

    /// Loads the images for a Shot filed after the panel opened: an evicted Preview or editor
    /// files its Shot once the palette has the stage, which is after `loadImages()` already ran
    /// (spec 24, story 103).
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
                self.observeShots(generation: generation)
            }
        }
    }

    /// Loads the images the panel shows: the stack's cards, and the large view at a size worth
    /// checking.
    private func loadImages() {
        let shots = shots
        let index = selectedIndex
        // The cards the stack draws at this selection, so the ones that just came into view
        // load into it.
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

    /// Reported the way Capture, the Preview, and the editor report: the palette must never take
    /// focus, so nothing it can show an alert on.
    private func report(_ error: any Error, doing action: String) {
        FileHandle.standardError.write(Data("Slots could not \(action): \(error)\n".utf8))
    }
}

extension PaletteScreen {
    /// A screen, in the shape the palette's rules read.
    init(_ screen: NSScreen) {
        self.init(frame: screen.frame, visible: screen.visibleFrame)
    }
}
