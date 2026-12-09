import AppKit
import Carbon.HIToolbox
import Observation
import SlotsKit
import SwiftUI

/// The editor: one Shot open for editing in a glass sheet that grew out of the Preview's card
/// (spec 24, Editor).
///
/// The sheet stays on top until it ends, takes the keys, and takes the mouse only over itself,
/// so every other click reaches the app underneath. The keys are `⌘↩` Done, `⌘⌫` Discard for a
/// new Shot, `⌘1`-`⌘5` the Slot Done files into, `⌘Z` and `⇧⌘Z` undo and redo, `Tab` into and
/// out of the Comment, the arrows and `⌫` the mark the sheet has selected, and
/// `V R E S A T D F Z C` the Markup tools while it is not typing. Every change goes through
/// `EditSession`, and Done or Discard ends the session.
@MainActor
@Observable
final class Editor {
    /// What the sheet is doing, which decides the flight it is on (spec 24, Motion).
    enum Phase: Equatable {
        /// Growing out of the Preview's card, its panes fading in behind the flight.
        case opening
        /// Resting: it takes the keys and the mouse over its sheet.
        case editing
        /// On its way into the Menu bar icon: the Store has the Shot's fate already.
        case filing
        /// Dropping away: a new Shot is gone.
        case discarding
    }

    /// The longest side the sheet asks the Shot's original for, in pixels: twice the size it
    /// draws it, so a Loupe has detail to magnify.
    private static let minimumPixels = 2000

    let shotID: Shot.ID
    /// Where the card and its Shot were when the Shot was handed over: the flight starts there.
    let handover: EditorHandover
    /// Whether the Shot is the Preview's, which is what gives it Slot chips and Discard. Read
    /// once, so the row does not change under the flight that files it.
    let isNewShot: Bool

    private(set) var phase = Phase.opening
    /// How far the glass and the Shot are along their flight, from 0 where it starts to 1 where
    /// it lands. `Morph` blends their position, size, and corner radius from this one value.
    private(set) var morph: CGFloat = 0
    /// How solid each surface is: the panes fade in behind the opening flight and out again
    /// before the sheet leaves.
    private(set) var glassOpacity: CGFloat = 1
    private(set) var shotOpacity: CGFloat = 1
    private(set) var panesOpacity: CGFloat = 0
    /// The Shot's untouched capture at the size the sheet draws it, with no Markup drawn into it:
    /// the sheet draws the Shot's Markup over it, by the same code Copy flattens it with
    /// (ADR 0005), so a mark stays editable after it is saved (spec 24, story 62).
    private(set) var image: CGImage?
    /// The Slot Done files a new Shot into, picked by its chip or `⌘1`-`⌘5`.
    private(set) var chosenSlot: Int
    /// The Comment as it is typed, which is what the sheet lays itself out from. It reaches the
    /// Store a moment after typing stops, so a keystroke never asks the Shot's image to render
    /// again (spec 24, Comment).
    private(set) var comment: String
    /// Whether the Comment has the keys, so `Tab` knows which way to go.
    var isCommentFocused = false
    /// Whether the last change was a Re-capture, which is what shows the row's Undo chip. The
    /// session's stack is not observable, so the editor keeps the answer here.
    private(set) var isRecaptured = false
    /// The tool the column has active, and whether pressing it again locked it on so it draws
    /// mark after mark (spec 24, stories 47-49).
    private(set) var tool = MarkupTool.select
    private(set) var isToolLocked = false
    /// The mark drawn last, or the mark Select picked, which the sheet outlines and the style bar
    /// floats above (spec 24, stories 56-57, 60).
    private(set) var selectedMark: Mark.ID?
    /// The drag in progress over the Shot, in image points, and the mark it is drawing: drawn as
    /// it goes, so a mark looks the same before and after it lands. `isDragging` is whether the
    /// pointer is down at all, since a drag's first step is a click, and a click is what takes the
    /// keys back (spec 24, story 42).
    private(set) var draft: MarkupDraft?
    /// How a press over a mark that is already on the Shot changes it. A whole drag is one edit,
    /// so the mark it started from is kept until the drag ends.
    private enum MarkGesture {
        case move(id: Mark.ID, from: Mark.Kind, grabbed: CGPoint)
        case resize(id: Mark.ID, from: Mark.Kind, grip: MarkupEditing.Grip)
    }
    private var gesture: MarkGesture?
    /// The mark the drag has, drawn where the pointer holds it in place of the Shot's own, so a
    /// mark looks the same before and after the drag lands (spec 24, story 57).
    private(set) var previewMark: Mark?
    private var isDragging = false
    /// What each tool draws its next mark with: each tool's own, for the editor's lifetime, and
    /// not a setting (spec 24, story 61).
    private(set) var styles = MarkupTool.defaultStyles
    /// The tool whose style the swatch shows while Select is active and no mark is selected.
    private(set) var lastDrawingTool = MarkupTool.rectangle

    /// Runs a fresh capture and hands the image back instead of filing a Shot: the app's Capture
    /// session in Re-capture mode (spec 24, Re-capture).
    var captureAgain: ((@escaping @MainActor (ScreenCapture.Captured?) -> Void) -> Void)?

    /// The Menu bar icon's frame in AppKit's screen space, which is where a filed Shot flies.
    var iconFrame: (() -> NSRect?)?
    /// Runs when a filed Shot is on its way to the icon, so the icon can show the tray glyph.
    var onFiling: (() -> Void)?
    /// Runs when the editor is over and the stage is empty again.
    var onEnd: (() -> Void)?

    private let store: Store
    private let stage: Stage
    /// The editor's claim on the stage. Another surface taking the stage acts as Done.
    private let owner = Stage.Owner()
    private let session: EditSession
    private let screen: NSScreen
    private var timer: Timer?
    /// The pending write of the Comment, and how long typing waits before it lands.
    private var commentWrite: Task<Void, Never>?
    private static let commentWriteDelay = Duration.milliseconds(300)
    /// Whether the sheet holds the mouse, which it does only while the pointer is over it.
    private var takesMouse = false
    /// Whether the editor has ended, so nothing ends it twice.
    private var isEnded = false
    /// Whether a Re-capture has the stage and the sheet is not drawn: the pointer poll must not
    /// take the mouse from the capture (spec 24, story 80).
    private var isHidden = false
    /// Which image load is the newest: an older one that lands late is dropped.
    private var loadGeneration = 0
    /// The `original` file the sheet's image was read from, so an undo that leaves the capture
    /// alone never decodes it again.
    private var loadedOriginal: String?
    /// Which flight is the newest: a flight only lands if none has replaced it.
    private var flight = 0

    init(store: Store, stage: Stage, shot: Shot.ID, handover: EditorHandover) {
        self.store = store
        self.stage = stage
        self.shotID = shot
        self.handover = handover
        self.screen = handover.screen
        self.session = EditSession(shot: shot, store: store)
        self.isNewShot = store.library.pendingShot == shot
        // A new Shot's Done files into the Current Slot until another chip is picked.
        self.chosenSlot = store.library.currentSlot
        self.comment = store.shots[shot]?.comment ?? ""
        owner.onEvicted = { [weak self] in self?.finishAtOnce() }
    }

    /// Whether a flight is taking the sheet away: nothing it can do runs a second time.
    private var isLeaving: Bool { phase == .filing || phase == .discarding }

    // MARK: - Showing

    /// Draws the sheet on the card's screen and flies it out of the card.
    func open() {
        pollPointer()
        showSheet()
        load()
        startPolling()

        let flight = self.flight
        Task { @MainActor in
            guard flight == self.flight else { return }
            // The panes arrive behind the flight: 0.2 s in, over 0.22 s (spec 24, Motion).
            withAnimation(.easeOut(duration: 0.22).delay(0.2)) { self.panesOpacity = 1 }
            withAnimation(
                .spring(response: 0.46, dampingFraction: 0.86),
                completionCriteria: .logicallyComplete
            ) {
                self.morph = 1
            } completion: {
                self.landed(flight)
            }
        }
    }

    /// Draws the sheet on its screen and takes the keys, with no flight: what `open` starts with,
    /// and how the sheet comes back after a Re-capture.
    private func showSheet() {
        isHidden = false
        stage.present(owner, on: screen, keyHandler: { [weak self] event in
            self?.handleKey(event) ?? false
        }, content: { [weak self] screen in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(EditorSheet(editor: self, screen: screen))
        })
        // The editor takes the keys without activating Slots, so its own keys work at once
        // (ADR 0006).
        stage.makeKey(on: screen, owner: owner)
    }

    /// The Shot's untouched capture at the size the sheet draws it, with its Markup drawn over it
    /// rather than into it. A later load replaces an older one still running, so a quick Re-capture
    /// never brings back the image it just replaced.
    private func load() {
        loadGeneration += 1
        let generation = loadGeneration
        loadedOriginal = shot?.original
        Task {
            let pixels = max(
                Self.minimumPixels,
                Int(frames.shot.width * screen.backingScaleFactor) * 2
            )
            do {
                let loaded = try await store.originalImage(for: shotID, maxPixelSize: pixels)
                guard generation == loadGeneration else { return }
                image = loaded
            } catch {
                report(error, doing: "show the Shot")
            }
        }
    }

    // MARK: - Geometry

    /// Where the sheet and its parts sit right now, in the stage's coordinates. The Comment's
    /// height is computed from its text and the width, so the sheet grows as it is typed.
    var frames: EditorFrames {
        EditorLayout.frames(shotPoints: shotPoints, comment: comment, on: EditorScreen(screen))
    }

    /// The Shot's size in image points, which is what the sheet sizes itself from: the cropped
    /// part when it has a crop, and the whole capture before one.
    var shotPoints: CGSize {
        guard let shot, shot.scale > 0 else { return .zero }
        return shot.crop?.size ?? imagePoints
    }

    /// The whole capture's size in image points, which is what a mark, and a Loupe's
    /// magnification, are measured against.
    var imagePoints: CGSize {
        guard let shot, shot.scale > 0 else { return .zero }
        return CGSize(
            width: shot.pixelSize.width / shot.scale,
            height: shot.pixelSize.height / shot.scale
        )
    }

    /// A point in AppKit's screen space, in the stage's coordinates.
    private func stagePoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - screen.frame.minX, y: screen.frame.maxY - point.y)
    }

    // MARK: - The Shot and its Slot

    var shot: Shot? { store.shots[shotID] }
    var currentSlot: Int { store.library.currentSlot }

    /// A Slot's name, or "Slot N" for one never renamed.
    func slotLabel(_ slot: Int) -> String {
        store.library.slots[slot - 1].name ?? "Slot \(slot)"
    }

    /// A saved Shot's Slot, which the control row shows as "<Slot name> · autosaves".
    var savedSlotLabel: String? {
        guard !isNewShot,
              let index = store.library.slots.firstIndex(where: { $0.shots.contains(shotID) })
        else { return nil }
        return slotLabel(index + 1)
    }

    /// How much of the control row's labels fits the sheet (spec 24, three steps).
    var controlRowStyle: EditorLayout.ControlRowStyle {
        let items = EditorLayout.ControlRowItems(
            slotLabels: (1...Library.slotCount).map(slotLabel),
            currentSlot: currentSlot,
            chosenSlot: chosenSlot,
            savedSlotLabel: savedSlotLabel,
            isNew: isNewShot,
            isRecaptured: isRecaptured
        )
        return EditorLayout.controlRowStyle(fitting: frames.controls.width, for: items)
    }

    // MARK: - Editing

    /// Sets the Comment from the field: the sheet follows the text at once, and the Store a
    /// moment after typing stops.
    func setComment(_ text: String) {
        guard text != comment else { return }
        comment = text
        commentWrite?.cancel()
        commentWrite = Task { @MainActor in
            try? await Task.sleep(for: Self.commentWriteDelay)
            guard !Task.isCancelled else { return }
            writeComment()
        }
    }

    /// Writes the Comment as it stands, as its own undo step: a saved Shot autosaves, and a new
    /// Shot's Comment goes with it when Done files it.
    private func writeComment() {
        commentWrite?.cancel()
        commentWrite = nil
        edit { $0.comment = comment }
    }

    /// Applies one change to the Shot as its own undo step.
    private func edit(_ change: (inout Shot) -> Void) {
        session.edit(change)
        // A change made after a Re-capture puts its Undo chip away.
        isRecaptured = session.isRecaptured
    }

    // MARK: - Markup

    /// A tool's style for its next mark, which is what the swatch shows when nothing is selected.
    func style(for tool: MarkupTool) -> Mark.Style {
        styles[tool] ?? tool.defaultStyle
    }

    /// The tool the swatch's popover styles: the selected mark's, or the column's own tool.
    var styleTool: MarkupTool {
        selectedMarkValue.map { MarkupTool.tool(for: $0.kind) }
            ?? (tool.isDrawing ? tool : lastDrawingTool)
    }

    /// The style the swatch shows and changes: the selected mark's, or the tool's next mark's.
    var style: Mark.Style {
        selectedMarkValue?.style ?? style(for: styleTool)
    }

    /// The selected mark, if the Markup still holds it: an undo may have taken it away.
    var selectedMarkValue: Mark? {
        guard let selectedMark else { return nil }
        return shot?.markup.marks.first { $0.id == selectedMark }
    }

    /// The mark the drag in progress draws, with its tool's style, for the sheet to show.
    var draftMark: Mark? {
        guard let draft, let kind = draft.kind else { return nil }
        return Mark(kind: kind, style: style(for: draft.tool))
    }

    /// What the sheet draws: the Shot's Markup with the mark the drag has in its new place.
    var shownMarkup: Markup {
        MarkupEditing.shown(shot?.markup ?? Markup(), with: previewMark)
    }

    /// The mark the sheet draws selected: the one the drag has, or the Shot's own.
    var shownSelectedMark: Mark? {
        previewMark ?? selectedMarkValue
    }

    /// Whether the sheet draws the selected mark's handles: only Select resizes a mark, and only
    /// where it is at rest (spec 24, story 57).
    var showsHandles: Bool {
        phase == .editing && tool == .select
    }

    /// How many image points one of the sheet's own points takes, which is what a click's
    /// tolerance is measured in: a Shot drawn small is no harder to pick than one drawn large.
    private var sheetScale: CGFloat {
        let width = frames.shot.width
        return width > 0 && shotPoints.width > 0 ? shotPoints.width / width : 1
    }

    /// Where the style bar floats: above the selected mark, kept inside the sheet
    /// (spec 24, story 60).
    var styleBarFrame: CGRect? {
        guard phase == .editing, let mark = shownSelectedMark,
              let bounds = MarkupDraft.bounds(of: mark.kind)
        else { return nil }
        return EditorLayout.styleBarFrame(
            above: stageRect(bounds),
            size: EditorLayout.styleBarSize(for: styleTool),
            in: frames.sheet
        )
    }

    /// A rect in image points, in the stage's coordinates: where the canvas draws it.
    private func stageRect(_ rect: CGRect) -> CGRect {
        guard let view = MarkupDraft.viewRect(
            rect,
            viewSize: frames.shot.size,
            crop: shot?.crop,
            shotPoints: shotPoints
        ) else { return frames.shot }
        return view.offsetBy(dx: frames.shot.minX, dy: frames.shot.minY)
    }

    /// Picks a tool, from its key or from a click on the column. Pressing the tool that is
    /// already on locks it there, so it draws mark after mark, or unlocks it again
    /// (spec 24, stories 48-49).
    func pick(_ tool: MarkupTool) {
        guard phase == .editing else { return }
        if tool == self.tool, tool.isDrawing {
            isToolLocked.toggle()
            return
        }
        self.tool = tool
        isToolLocked = false
        if tool.isDrawing {
            lastDrawingTool = tool
            // A drawing tool draws over the marks already there; only Select picks one.
            selectedMark = nil
        }
        // A mark being drawn, or a mark being moved, belongs to the tool that was on; switching
        // tools abandons it.
        draft = nil
        gesture = nil
        previewMark = nil
    }

    /// A drag over the Shot, in the canvas's own coordinates: a drawing tool starts the mark and
    /// follows the pointer, and Select picks, moves, or resizes a mark already on the Shot. Shift
    /// is the drawing and resizing constraint. A drawing tool draws over the marks already there;
    /// only Select picks one (spec 24, stories 46-51, 55, 57).
    func dragMark(to point: CGPoint, shift: Bool) {
        guard phase == .editing else { return }
        let isFirst = !isDragging
        if isFirst {
            isDragging = true
            takeKeys()
        }
        let point = imagePoint(point)
        guard tool.isDrawing else {
            guard tool == .select else { return }
            if isFirst {
                grab(at: point)
            } else {
                dragGesture(to: point, shift: shift)
            }
            return
        }
        guard var draft else {
            self.draft = MarkupDraft(tool: tool, path: [point], isConstrained: shift)
            return
        }
        draft.isConstrained = shift
        if draft.tool == .pen || draft.tool == .highlighter {
            // A freehand stroke follows the pointer, keeping every step that moves at all.
            if let last = draft.path.last,
               hypot(point.x - last.x, point.y - last.y) >= MarkupDraft.strokeStep {
                draft.path.append(point)
            }
        } else {
            // A shape only needs where the drag started and where it is now.
            draft.path = [draft.path[0], point]
        }
        self.draft = draft
    }

    /// What a press with Select takes hold of: a handle of the selected mark, the topmost mark
    /// under the pointer, or nothing, which deselects (spec 24, stories 57, 63).
    private func grab(at point: CGPoint) {
        if let selected = selectedMarkValue,
           let handle = MarkupEditing.handle(
               at: point,
               of: selected.kind,
               tolerance: MarkupEditing.handleTolerance * sheetScale
           ) {
            gesture = .resize(id: selected.id, from: selected.kind, grip: handle.grip)
            return
        }
        guard let id = MarkupEditing.pick(
            at: point,
            in: shot?.markup ?? Markup(),
            tolerance: MarkupEditing.pickTolerance * sheetScale
        ), let mark = shot?.markup.marks.first(where: { $0.id == id }) else {
            selectedMark = nil
            return
        }
        selectedMark = id
        gesture = .move(id: id, from: mark.kind, grabbed: point)
    }

    /// Moves or resizes the mark the press took hold of, and shows it where the pointer has it.
    private func dragGesture(to point: CGPoint, shift: Bool) {
        guard let gesture else { return }
        switch gesture {
        case .move(let id, let from, let grabbed):
            let delta = CGVector(dx: point.x - grabbed.x, dy: point.y - grabbed.y)
            show(id: id, kind: MarkupEditing.moved(from, by: delta))
        case .resize(let id, let from, let grip):
            show(id: id, kind: MarkupEditing.resized(from, grip: grip, to: point, isConstrained: shift))
        }
    }

    /// Puts the mark the drag has in the sheet's place for it, in its own style. The whole drag
    /// becomes one edit when it ends; until then the Shot keeps the mark where it started.
    private func show(id: Mark.ID, kind: Mark.Kind) {
        guard let mark = shot?.markup.marks.first(where: { $0.id == id }) else { return }
        previewMark = Mark(id: id, kind: kind, style: mark.style)
    }

    /// The drag's end: what it drew becomes one undo step and the selected mark, the mark it moved
    /// or resized takes the place it ended at as one undo step, and a tool that is not locked goes
    /// back to Select (spec 24, stories 48-49, 56-57).
    ///
    /// A drag that changed nothing files nothing: no mark, and no undo step.
    func endMark() {
        isDragging = false
        if gesture != nil {
            gesture = nil
            let preview = previewMark
            previewMark = nil
            if let preview,
               let index = shot?.markup.marks.firstIndex(where: { $0.id == preview.id }) {
                edit { $0.markup.marks[index] = preview }
            }
            return
        }
        guard let draft else { return }
        self.draft = nil
        guard let kind = draft.kind else { return }
        let mark = Mark(kind: kind, style: style(for: draft.tool))
        edit { $0.markup.marks.append(mark) }
        selectedMark = mark.id
        if !isToolLocked {
            tool = .select
        }
    }

    /// An arrow key: moves the selected mark by 1 pt, or by 10 pt with Shift, as one edit each
    /// (spec 24, story 57).
    func nudge(by direction: CGVector, far: Bool) -> Bool {
        guard phase == .editing, !isCommentFocused, let selected = selectedMarkValue,
              let index = shot?.markup.marks.firstIndex(where: { $0.id == selected.id })
        else { return false }
        let step: CGFloat = far ? 10 : 1
        let delta = CGVector(dx: direction.dx * step, dy: direction.dy * step)
        let kind = MarkupEditing.moved(selected.kind, by: delta)
        edit { $0.markup.marks[index].kind = kind }
        return true
    }

    /// `⌫`, and the style bar's Delete: removes the selected mark as one edit (spec 24, story 58).
    /// The `⌫` key asks whether the Comment has the keys before it comes here; the style bar's
    /// button deletes whatever has the keys.
    func deleteSelectedMark() -> Bool {
        guard phase == .editing, let selectedMark, selectedMarkValue != nil else { return false }
        edit { $0.markup.marks.removeAll { $0.id == selectedMark } }
        self.selectedMark = nil
        return true
    }

    /// A point in the canvas's coordinates in image points, which is the Shot's cropped part.
    private func imagePoint(_ point: CGPoint) -> CGPoint {
        let mapped = MarkupDraft.imagePoint(
            point,
            viewSize: frames.shot.size,
            imagePoints: shotPoints
        )
        guard let crop = shot?.crop else { return mapped }
        return CGPoint(x: mapped.x + crop.minX, y: mapped.y + crop.minY)
    }

    /// Changes the style the swatch shows: the selected mark's, and its tool's next mark's
    /// (spec 24, stories 60-61).
    func restyle(_ change: (inout Mark.Style) -> Void) {
        var style = self.style
        change(&style)
        guard style != self.style else { return }
        // The tool remembers how it drew, so the next mark of its kind looks like this one.
        styles[styleTool] = style
        guard let selectedMark,
              let index = shot?.markup.marks.firstIndex(where: { $0.id == selectedMark })
        else { return }
        edit { $0.markup.marks[index].style = style }
    }

    /// Picks the Slot Done files into: a chip, or `⌘1`-`⌘5`.
    func pick(_ slot: Int) {
        guard phase == .editing, isNewShot, (1...Library.slotCount).contains(slot) else { return }
        chosenSlot = slot
    }

    /// `⌘Z`, and the "Re-captured" chip: the session's one stack, so Markup, crop, Comment and
    /// Re-capture all undo the same way (spec 24, Undo and Re-capture).
    func undo() {
        guard !isLeaving, !isEnded else { return }
        // A Comment typed in the last moment is a change like any other, and it goes onto the
        // stack before the one being undone.
        writeComment()
        guard session.undoManager.canUndo else { return }
        session.undoManager.undo()
        refresh()
    }

    /// `⇧⌘Z`: the same stack, forwards.
    func redo() {
        guard !isLeaving, !isEnded else { return }
        writeComment()
        // A Comment that landed just now is a new change, and it took the redo away.
        guard session.undoManager.canRedo else { return }
        session.undoManager.redo()
        refresh()
    }

    /// Re-capture (saved Shots only): the sheet leaves the stage while the normal capture runs,
    /// and comes back on its screen with the new image, in the same state (spec 24, Re-capture).
    func recapture() {
        guard phase == .editing, !isNewShot, !isLeaving, !isEnded, !isHidden,
              let captureAgain else { return }
        // The Comment lands first: the Re-capture is the step the chip and `⌘Z` undo.
        writeComment()
        releaseMouse()
        isHidden = true
        // The capture draws in this same turn: the stage changes hands without being
        // emptied, and the editor is not told it was replaced by its own Re-capture.
        stage.release(owner)
        captureAgain { [weak self] captured in
            self?.recaptured(captured)
        }
    }

    /// The capture's answer: a taken image replaces the Shot's, resets the sheet to the Shot as it
    /// now stands, and puts it back with no flight. A cancel puts it back untouched.
    private func recaptured(_ captured: ScreenCapture.Captured?) {
        // A Hotkey that acted as Done while the capture ran ends the editor, and it stays ended.
        guard !isEnded else { return }
        guard let captured else {
            showSheet()
            pollPointer()
            return
        }
        do {
            try session.recapture(
                png: try captured.png(),
                pixelSize: captured.pixelSize,
                scale: captured.scale
            )
        } catch {
            report(error, doing: "Re-capture the Shot")
        }
        isRecaptured = session.isRecaptured
        showSheet()
        load()
        pollPointer()
    }

    /// Re-reads what the sheet shows from the Store: the image, its size, and the Comment, which
    /// is what an undo or a redo of any step leaves behind (spec 24, story 75).
    private func refresh() {
        comment = shot?.comment ?? ""
        isRecaptured = session.isRecaptured
        // A drag must not outlive the Markup it was drawn on, and an undo can take the selected
        // mark away. A mark that is gone cannot be restyled or moved, so it stops being selected
        // (spec 24, story 60).
        draft = nil
        gesture = nil
        previewMark = nil
        if let selectedMark, shot?.markup.marks.contains(where: { $0.id == selectedMark }) != true {
            self.selectedMark = nil
        }
        // Only a Re-capture swaps the capture: a mark's undo is drawn from the Markup itself.
        if shot?.original != loadedOriginal {
            load()
        }
    }

    /// Copy: the Shot as the editor shows it, without closing the editor (spec 24, story 41).
    func copy() {
        guard phase == .editing else { return }
        // A Comment typed in the last 300 ms is still on its way to the Store, and Copy reads the
        // Shot from the Store: the pending write lands first, so what is copied is what is shown.
        writeComment()
        Task {
            do {
                try await store.copy(shotID)
            } catch {
                report(error, doing: "copy Shot \(shotID.uuidString)")
            }
        }
    }

    // MARK: - Ending

    /// `⌘↩`, and the Done button: a new Shot is filed into the chosen Slot, a saved one keeps
    /// its place, and the sheet flies into the Menu bar icon.
    func done() {
        guard !isLeaving, !isEnded else { return }
        file()
        endSession(.done(intoSlot: chosenSlot))
        // A sheet still arriving finishes at once rather than flying again.
        if phase == .editing {
            startLeaving(.filing)
        } else {
            end()
        }
    }

    /// The Discard button, and `⌘⌫`: a new Shot's folder goes, and the sheet drops away. A
    /// saved Shot has no Discard, so it keeps what it already has.
    func discard() {
        guard isNewShot, !isLeaving, !isEnded else { return }
        discardShot()
        endSession(.discard)
        // A sheet still arriving drops without the flight, so the Shot is gone at once.
        if phase == .editing {
            startLeaving(.discarding)
        } else {
            end()
        }
    }

    /// Done without a flight, for a Capture or palette Hotkey pressed while the editor is open
    /// (spec 24, story 45): the Shot is filed at once, so what follows starts over an empty
    /// stage and never loses an edit.
    func finishAtOnce() {
        guard !isEnded else { return }
        if phase == .opening || phase == .editing {
            file()
            endSession(.done(intoSlot: chosenSlot))
        }
        end()
    }

    /// Done's Store change, at the action: the Shot leaves the Preview's hands now, so a crash
    /// or a Hotkey right after it costs nothing.
    private func file() {
        guard isNewShot else { return }
        do {
            try store.filePendingShot(into: chosenSlot)
        } catch {
            report(error, doing: "file Shot \(shotID.uuidString)")
        }
    }

    /// Discard's Store change, at the action: only an explicit Discard loses a Shot.
    private func discardShot() {
        do {
            try store.discardPendingShot()
        } catch {
            report(error, doing: "discard Shot \(shotID.uuidString)")
        }
    }

    /// Ends the edit session: its stack goes, the Shot's write lands, and the images its
    /// `shot.json` no longer references go with them.
    private func endSession(_ end: EditSession.End) {
        writeComment()
        let session = session
        Task {
            do {
                try await session.end(end)
            } catch {
                report(error, doing: "end the Shot's edit")
            }
        }
    }

    /// Starts the flight out: the panes go at once, and the Shot and the glass fly to the Menu
    /// bar icon or drop away (spec 24, Motion). The start is drawn in this turn and animated in
    /// the next, so SwiftUI does not merge the reset with the animation.
    private func startLeaving(_ leaving: Phase) {
        releaseMouse()
        phase = leaving
        morph = 0
        flight += 1
        let flight = self.flight
        if leaving == .filing {
            onFiling?()
        }
        Task { @MainActor in
            guard flight == self.flight else { return }
            withAnimation(.easeOut(duration: 0.1)) { self.panesOpacity = 0 }
            switch leaving {
            case .filing:
                withAnimation(.easeOut(duration: 0.21).delay(0.21)) {
                    self.glassOpacity = 0
                    self.shotOpacity = 0
                }
                withAnimation(
                    .spring(response: 0.42, dampingFraction: 0.92),
                    completionCriteria: .logicallyComplete
                ) {
                    self.morph = 1
                } completion: {
                    self.landed(flight, in: .gone)
                }
            default:
                withAnimation(.easeIn(duration: 0.22)) {
                    self.glassOpacity = 0
                    self.shotOpacity = 0
                }
                withAnimation(.easeIn(duration: 0.22), completionCriteria: .logicallyComplete) {
                    self.morph = 1
                } completion: {
                    self.landed(flight, in: .gone)
                }
            }
        }
    }

    /// What a flight lands in: the sheet at rest, or the stage emptied.
    private enum Landing {
        case resting
        case gone
    }

    /// Ends a flight, unless a newer one has replaced it: a sheet emptied underneath a flight
    /// must not be emptied again when that flight's animation catches up.
    private func landed(_ flight: Int, in landing: Landing = .resting) {
        guard flight == self.flight else { return }
        switch landing {
        case .resting:
            guard phase == .opening else { return }
            phase = .editing
            pollPointer()
        case .gone:
            end()
        }
    }

    /// Empties the stage and stops the pointer poll: the sheet is gone.
    private func end() {
        guard !isEnded else { return }
        isEnded = true
        // A flight still on its way must not empty the stage the next surface draws on.
        flight += 1
        commentWrite?.cancel()
        commentWrite = nil
        stopPolling()
        releaseMouse()
        stage.clear(owner)
        onEnd?()
    }

    // MARK: - Keys

    /// The keys the sheet answers to. Everything else goes where it would have gone.
    func handleKey(_ event: NSEvent) -> Bool {
        guard !isLeaving else { return false }
        let flags = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad])

        if flags == .command,
           event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
            done()
            return true
        }
        if flags == .command, event.keyCode == UInt16(kVK_Delete) {
            // Discard is for a new Shot only; a saved Shot has no way to lose its edits, and
            // ⌘⌫ belongs to the Comment.
            guard isNewShot else { return false }
            discard()
            return true
        }
        if flags == .command,
           let characters = event.charactersIgnoringModifiers,
           let slot = Int(characters), (1...Library.slotCount).contains(slot) {
            // The Slot chips are a new Shot's too; on a saved Shot the keys go where they would
            // have gone.
            guard isNewShot else { return false }
            pick(slot)
            return true
        }
        // `⌘Z` and `⇧⌘Z` are the session's stack. In the Comment they are the text view's own
        // typing undo, so the field keeps them (spec 24, story 76).
        if event.keyCode == UInt16(kVK_ANSI_Z), flags == .command || flags == [.command, .shift] {
            guard !isCommentFocused else { return false }
            if flags == .command {
                undo()
            } else {
                redo()
            }
            return true
        }
        if flags.isEmpty, event.keyCode == UInt16(kVK_Tab) {
            isCommentFocused.toggle()
            return true
        }
        // `Esc` leaves the Comment, then deselects the mark, and otherwise puts a drawing tool
        // back to Select (spec 24, story 63).
        if flags.isEmpty, event.keyCode == UInt16(kVK_Escape) {
            if isCommentFocused {
                isCommentFocused = false
                return true
            }
            guard phase == .editing else { return false }
            if selectedMark != nil {
                selectedMark = nil
                return true
            }
            if tool != .select {
                pick(.select)
                return true
            }
            return false
        }
        // Arrows nudge the selected mark and `⌫` deletes it: both are the sheet's while the
        // Comment does not have the keys, and each press is one edit (spec 24, stories 57-58).
        if !isCommentFocused, phase == .editing {
            if event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
               let direction = Self.nudgeDirection(event.keyCode) {
                return nudge(by: direction, far: flags.contains(.shift))
            }
            if flags.isEmpty, event.keyCode == UInt16(kVK_Delete) {
                return deleteSelectedMark()
            }
        }
        // The tools are on the left hand, and they are letters: the Comment keeps its typing
        // (spec 24, story 47).
        if flags.isEmpty, !isCommentFocused, phase == .editing,
           let character = event.charactersIgnoringModifiers?.first,
           let tool = MarkupTool.tool(for: character) {
            pick(tool)
            return true
        }
        return false
    }

    /// A click on the sheet: the editor takes the keys back without activating Slots, after a
    /// click on the app underneath took them away (spec 24, story 42).
    func takeKeys() {
        stage.makeKey(on: screen, owner: owner)
    }

    /// The direction an arrow key nudges in image points, where y grows down the Shot.
    private static func nudgeDirection(_ keyCode: UInt16) -> CGVector? {
        switch Int(keyCode) {
        case kVK_LeftArrow: CGVector(dx: -1, dy: 0)
        case kVK_RightArrow: CGVector(dx: 1, dy: 0)
        case kVK_UpArrow: CGVector(dx: 0, dy: -1)
        case kVK_DownArrow: CGVector(dx: 0, dy: 1)
        default: nil
        }
    }

    // MARK: - The mouse

    /// Starts reading the pointer, which is what decides when the stage takes the mouse.
    private func startPolling() {
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            // The run loop runs this on the main thread, which is where the poll belongs.
            MainActor.assumeIsolated { self?.pollPointer() }
        }
        // Common modes, so the poll keeps moving while a drag tracks the pointer.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    /// Hands the mouse to the sheet, or back to the app underneath: it takes clicks only while
    /// the pointer is over the sheet or the tool column (spec 24, story 42). The keys are a
    /// click's, not the pointer's, so hovering never takes them from the app underneath.
    private func pollPointer() {
        // While a Re-capture owns the stage the poll takes nothing: the capture needs the whole
        // screen's mouse (spec 24, story 80).
        guard phase == .editing, !isHidden else {
            releaseMouse()
            return
        }
        let isInside = frames.takes(stagePoint(NSEvent.mouseLocation))
        guard isInside != takesMouse else { return }
        guard isInside else {
            releaseMouse()
            return
        }
        takesMouse = true
        stage.takeMouse(true, on: screen, owner: owner)
    }

    /// Gives the mouse back to the app underneath, and drops the drag the pointer took with it: a
    /// drag that leaves the sheet never sees its own end.
    private func releaseMouse() {
        draft = nil
        gesture = nil
        previewMark = nil
        isDragging = false
        guard takesMouse else { return }
        takesMouse = false
        stage.takeMouse(false, on: screen, owner: owner)
    }

    /// Reported the way Capture and the Preview report: the editor must never take focus, so
    /// nothing it can show an alert on.
    private func report(_ error: any Error, doing action: String) {
        FileHandle.standardError.write(Data("Slots could not \(action): \(error)\n".utf8))
    }
}
