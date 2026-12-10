import AppKit
import Carbon.HIToolbox
import Observation
import SlotsKit
import SwiftUI

/// The editor: one Shot open for editing in a glass sheet that grew out of the Preview's card
/// (spec 24, Editor).
///
/// The sheet stays on top until it ends, takes the keys, and takes the mouse only over itself,
/// so every other click reaches the app underneath. The keys are `⌘↩` Save, `⌘⌫` Discard for a
/// new Shot, `⌘1`-`⌘5` the Slot Save files into, `⌘Z` and `⇧⌘Z` undo and redo, `Tab` into and
/// out of the Comment, `↩` the selected text mark to type in or the crop box to apply, `Esc` out
/// of a typing, a crop, or a selection, the arrows and `⌫` the mark the sheet has selected, and
/// `V R E S A T D F Z C` the Markup tools while it is not typing. Every change goes through
/// `EditSession`, and Save or Discard ends the session.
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
        case resize(id: Mark.ID, from: Mark.Kind, grip: MarkupEditing.Grip, filled: Bool)
    }
    private var gesture: MarkGesture?
    /// What a press in Crop mode changes: the box it is drawn from, and the grip, the point, or the
    /// corner the press took hold of. A whole drag is one box, so the press's own box is kept until
    /// the drag ends (spec 24, story 67).
    private enum CropDrag {
        /// A corner or an edge being dragged, and the box it took hold of.
        case grip(CropBox.Grip, from: CGRect)
        /// The box being moved, and the point it was taken hold of at.
        case move(from: CGRect, grabbed: CGPoint)
        /// A new box being drawn, from where the press landed.
        case newBox(anchor: CGPoint)
    }
    /// The box while the Crop tool has the sheet, in image points: nil when the Shot is edited as
    /// usual.
    private(set) var cropBox: CGRect?
    private var cropDrag: CropDrag?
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
        EditorLayout.frames(
            shotPoints: shotPoints,
            comment: comment,
            on: EditorScreen(screen),
            cropping: isCropping
        )
    }

    /// Whether the box is being drawn: the Crop tool has the sheet, the row is Reset, Cancel,
    /// Apply, and the canvas shows the whole image (spec 24, stories 64-68).
    var isCropping: Bool { cropBox != nil }

    /// The Shot's size in image points, which is what the sheet sizes itself from: the cropped
    /// part when it has a crop, and the whole capture before one. While cropping it is the whole
    /// capture, whose marks outside the crop are on show (spec 24, stories 65-66).
    var shotPoints: CGSize {
        guard let shot, shot.scale > 0 else { return .zero }
        if isCropping { return imagePoints }
        return shot.crop?.size ?? imagePoints
    }

    /// The crop the canvas draws with: none while the box is being drawn, so the image it is
    /// drawn over is the whole capture.
    var canvasCrop: CGRect? { isCropping ? nil : shot?.crop }

    /// Where the crop box sits on the canvas, in its own points, which is where the overlay draws
    /// it.
    var cropBoxRect: CGRect? {
        guard let cropBox else { return nil }
        return MarkupDraft.viewRect(
            cropBox,
            viewSize: frames.shot.size,
            crop: nil,
            shotPoints: imagePoints
        )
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
        // While cropping the row is Reset, Cancel, and Apply: three short buttons, always labelled.
        guard !isCropping else { return .full }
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
    /// Shot's Comment goes with it when Done files it. The step carries the Comment's own name, so
    /// `⌘Z` under a crop box can undo the typing without reaching the Markup under the box.
    private func writeComment() {
        commentWrite?.cancel()
        commentWrite = nil
        session.editComment { $0.comment = comment }
        // A Comment written after a Re-capture puts its Undo chip away.
        isRecaptured = session.isRecaptured
    }

    /// Applies one change to the Shot as its own undo step.
    private func edit(_ change: (inout Shot) -> Void) {
        session.edit(change)
        // A change made after a Re-capture puts its Undo chip away.
        isRecaptured = session.isRecaptured
    }

    // MARK: - Cropping

    /// The whole capture, in image points, which is the crop box's room.
    private var cropImage: CGRect { CGRect(origin: .zero, size: imagePoints) }

    /// Enters Crop mode: the box starts at the Shot's own crop, or around the whole image, and the
    /// sheet grows to the whole image with room for the handles (spec 24, stories 64, 66-68).
    private func startCrop() {
        // The box is the only thing the sheet answers to while it is drawn: no selection, no
        // handles, and nothing half drawn.
        draft = nil
        gesture = nil
        previewMark = nil
        selectedMark = nil
        isToolLocked = false
        tool = .crop
        cropDrag = nil
        cropBox = shot?.crop ?? cropImage
    }

    /// A drag in Crop mode, in the canvas's own coordinates: the press takes hold of a corner, an
    /// edge, the box's inside, or the image outside it, and the box follows the pointer
    /// (spec 24, story 67).
    func dragCrop(to point: CGPoint) {
        guard phase == .editing, let box = cropBox else { return }
        let image = cropImage
        let point = MarkupDraft.imagePoint(
            point,
            viewSize: frames.shot.size,
            imagePoints: imagePoints
        )
        if cropDrag == nil {
            // The grab areas are measured in the sheet's points, so a Shot drawn small is no harder
            // to take hold of than one drawn large.
            guard let target = CropBox.target(
                at: point,
                of: box,
                in: image,
                cornerGrab: CropBox.cornerGrab * sheetScale,
                edgeGrab: CropBox.edgeGrab * sheetScale
            ) else { return }
            takeKeys()
            cropDrag = switch target {
            case .grip(let grip): .grip(grip, from: box)
            case .move: .move(from: box, grabbed: point)
            case .newBox: .newBox(anchor: point)
            }
        }
        switch cropDrag {
        case .grip(let grip, let from):
            cropBox = CropBox.resized(from, grip: grip, to: point, in: image)
        case .move(let from, let grabbed):
            cropBox = CropBox.moved(
                from,
                by: CGVector(dx: point.x - grabbed.x, dy: point.y - grabbed.y),
                in: image
            )
        case .newBox(let anchor):
            // A press that has not travelled yet is a click, not a drag: the box it would draw is
            // the rules' to refuse (spec 24, story 67).
            if let drawn = CropBox.drawn(from: anchor, to: point, in: image) {
                cropBox = drawn
            }
        case nil:
            break
        }
    }

    /// The drag's end: the box stays where the pointer left it, which is not a change to the Shot
    /// until Apply (spec 24, story 68).
    func endCropDrag() {
        cropDrag = nil
    }

    /// Apply: the box becomes the Shot's crop as one undo step, and the sheet sizes itself to the
    /// cropped part. A box around the whole image clears the crop (spec 24, stories 64, 68).
    func applyCrop() {
        guard phase == .editing, let box = cropBox else { return }
        let crop = CropBox.crop(for: box, in: cropImage)
        leaveCrop()
        edit { $0.crop = crop }
    }

    /// Cancel: the box goes, and the Shot keeps the crop it had (spec 24, story 68).
    func cancelCrop() {
        guard isCropping else { return }
        leaveCrop()
    }

    /// Reset: the box goes back around the whole image, and Crop mode stays on (spec 24, story 68).
    func resetCrop() {
        guard isCropping else { return }
        cropDrag = nil
        cropBox = cropImage
    }

    /// Out of Crop mode, without touching the Shot: the box goes and the column goes back to
    /// Select, which is where `Esc` leaves a mode.
    private func leaveCrop() {
        cropBox = nil
        cropDrag = nil
        tool = .select
        isToolLocked = false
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

    // MARK: - Typing a text mark

    /// The text mark being typed in place: a click with the Text tool starts one, and a
    /// double-click or `↩` opens a mark already on the Shot (spec 24, stories 53, 59).
    struct TextEdit: Equatable {
        /// The mark as it stands, with the box the text needs so far.
        var mark: Mark
        /// Whether the Shot does not have the mark yet: a new mark left empty files nothing.
        let isNew: Bool
    }

    /// The typing session, while there is one. One session is one `session.edit` when it ends.
    private(set) var textEdit: TextEdit?

    /// The mark being typed, which the field over the canvas draws in place of the canvas.
    var editingText: Mark? { textEdit?.mark }

    /// Where the mark being typed sits on the canvas, in the canvas's own points.
    var textEditRect: CGRect? {
        guard let textEdit, let bounds = MarkupDraft.bounds(of: textEdit.mark.kind)
        else { return nil }
        return MarkupDraft.viewRect(
            bounds,
            viewSize: frames.shot.size,
            crop: shot?.crop,
            shotPoints: shotPoints
        )
    }

    /// How many points of the canvas one image point takes, which is what the typed letters and
    /// their label are drawn at.
    private var canvasScale: CGFloat {
        sheetScale > 0 ? 1 / sheetScale : 1
    }

    /// The size the typed letters are drawn at on the canvas, in its own points.
    var textEditFontSize: CGFloat {
        guard let textEdit, case .text(_, _, let fontSize) = textEdit.mark.kind else { return 0 }
        return fontSize * canvasScale
    }

    /// The room a filled label keeps inside its box, in the canvas's own points.
    var textEditInset: CGFloat {
        MarkupText.textInset(filled: textEdit?.mark.style.filled ?? false) * canvasScale
    }

    /// The corners of the label behind the typed letters, in the canvas's own points.
    var textEditCornerRadius: CGFloat {
        MarkupText.labelCornerRadius * canvasScale
    }

    /// What the sheet draws: the Shot's Markup with the mark the drag has in its new place.
    var shownMarkup: Markup {
        var markup = MarkupEditing.shown(shot?.markup ?? Markup(), with: previewMark)
        // The field draws the mark being typed, in place, so the canvas draws every other mark.
        guard let textEdit, !textEdit.isNew else { return markup }
        markup.marks.removeAll { $0.id == textEdit.mark.id }
        return markup
    }

    /// The mark the sheet draws selected: the one being typed, the one the drag has, or the
    /// Shot's own.
    var shownSelectedMark: Mark? {
        editingText ?? previewMark ?? selectedMarkValue
    }

    /// Whether the sheet draws the selected mark's handles: only Select resizes a mark, only
    /// where it is at rest, and never while a mark is being typed in (spec 24, story 57).
    var showsHandles: Bool {
        phase == .editing && tool == .select && textEdit == nil
    }

    /// How many image points one of the sheet's own points takes, which is what a click's
    /// tolerance is measured in: a Shot drawn small is no harder to pick than one drawn large.
    private var sheetScale: CGFloat {
        let width = frames.shot.width
        return width > 0 && shotPoints.width > 0 ? shotPoints.width / width : 1
    }

    /// Where the style bar floats: above the selected mark, kept inside the sheet
    /// (spec 24, story 60). It is away while a mark is being typed in, which the field's caret and
    /// the box's outline are enough for.
    var styleBarFrame: CGRect? {
        guard phase == .editing, textEdit == nil, let mark = shownSelectedMark,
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
        // A mark being typed in is finished by whatever comes next, before the tool changes.
        finishText()
        if tool == .crop {
            // Crop is a mode of its own: pressing it again leaves the box where it is.
            guard !isCropping else { return }
            startCrop()
            return
        }
        // Any other tool leaves Crop mode without applying the box, the way Cancel does: the crop
        // is not a change to the Shot until Apply (spec 24, story 68).
        if isCropping {
            leaveCrop()
        }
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
    /// only Select picks one (spec 24, stories 46-51, 55, 57). The Text tool is click-to-type: its
    /// click edits the text mark under it or starts one there (spec 24, stories 53, 59).
    func dragMark(to point: CGPoint, shift: Bool) {
        // While the crop box is drawn the canvas takes no drag: the box does (spec 24, story 67).
        guard phase == .editing, !isCropping else { return }
        let isFirst = !isDragging
        if isFirst {
            isDragging = true
            takeKeys()
            // A press on the Shot ends the typing it interrupts, before it does anything else.
            finishText()
        }
        // The tool the press works with is the one finishing the typing left behind: an unlocked
        // Text tool has put itself back to Select, so the press picks or deselects as Select does
        // rather than starting a second text mark (spec 24, stories 48, 53, 59).
        let tool = self.tool
        let point = imagePoint(point)
        if tool == .text {
            if isFirst {
                clickText(at: point)
            }
            return
        }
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
    /// under the pointer, or nothing, which deselects (spec 24, stories 57, 63). A second press on
    /// a text mark within the double-click interval opens it for typing instead (story 59).
    private func grab(at point: CGPoint) {
        let isDoubleClick = isSecondClick(at: point)
        if isDoubleClick, let mark = textMark(at: point) {
            gesture = nil
            previewMark = nil
            editText(mark)
            return
        }
        if let selected = selectedMarkValue,
           let handle = MarkupEditing.handle(
               at: point,
               of: selected.kind,
               tolerance: MarkupEditing.handleTolerance * sheetScale
           ) {
            gesture = .resize(
                id: selected.id,
                from: selected.kind,
                grip: handle.grip,
                filled: selected.style.filled
            )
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
        case .resize(let id, let from, let grip, let filled):
            show(
                id: id,
                kind: MarkupEditing.resized(
                    from,
                    grip: grip,
                    to: point,
                    isConstrained: shift,
                    filled: filled
                )
            )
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

    // MARK: - Typing text

    /// The last press on the Shot, and where it landed, which is what tells a double-click from
    /// two clicks (spec 24, story 59).
    private var lastPress: (time: TimeInterval, point: CGPoint)?
    /// How far from the first press a second one still makes a double-click, in points of the
    /// sheet.
    private static let doubleClickSlop: CGFloat = 3

    /// Whether a press is the second of a double-click: within the system's double-click interval,
    /// and near the press before it.
    private func isSecondClick(at point: CGPoint) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        defer { lastPress = (now, point) }
        guard let lastPress else { return false }
        return now - lastPress.time <= NSEvent.doubleClickInterval
            && hypot(point.x - lastPress.point.x, point.y - lastPress.point.y)
                <= Self.doubleClickSlop * sheetScale
    }

    /// A click with the Text tool: it types into the text mark under the pointer, or starts a new
    /// one where it landed (spec 24, stories 53, 59).
    private func clickText(at point: CGPoint) {
        if let mark = textMark(at: point) {
            editText(mark)
            return
        }
        let style = style(for: .text)
        let fontSize = MarkupText.fontSize(for: style.weight)
        let mark = Mark(
            kind: .text(
                text: "",
                frame: MarkupText.frame(
                    for: "",
                    fontSize: fontSize,
                    at: point,
                    filled: style.filled
                ),
                fontSize: fontSize
            ),
            style: style
        )
        textEdit = TextEdit(mark: mark, isNew: true)
        selectedMark = nil
    }

    /// The text mark under a point, which a click with the Text tool types into rather than
    /// drawing over (spec 24, story 59).
    private func textMark(at point: CGPoint) -> Mark? {
        let markup = shot?.markup ?? Markup()
        guard let id = MarkupEditing.pick(
            at: point,
            in: markup,
            tolerance: MarkupEditing.pickTolerance * sheetScale
        ), let mark = markup.marks.first(where: { $0.id == id }), case .text = mark.kind
        else { return nil }
        return mark
    }

    /// Opens a text mark that is already on the Shot for typing in place: its own text, size and
    /// corner, and its style (spec 24, story 59).
    private func editText(_ mark: Mark) {
        guard phase == .editing, case .text = mark.kind else { return }
        textEdit = TextEdit(mark: mark, isNew: false)
        selectedMark = mark.id
    }

    /// The text as it is typed: the box follows it, down and right from where it was placed
    /// (spec 24, story 53).
    func setText(_ text: String) {
        guard var textEdit, case .text(let typed, let frame, let fontSize) = textEdit.mark.kind,
              typed != text
        else { return }
        textEdit.mark.kind = .text(
            text: text,
            frame: MarkupText.frame(
                for: text,
                fontSize: fontSize,
                at: frame.origin,
                filled: textEdit.mark.style.filled
            ),
            fontSize: fontSize
        )
        self.textEdit = textEdit
    }

    /// Ends the typing: `↩`, `Esc`, another press or another tool. What was typed becomes one
    /// `session.edit` — an empty text mark is removed, and a new one left empty files nothing at
    /// all (spec 24, stories 59, Undo).
    func finishText() {
        guard let textEdit else { return }
        self.textEdit = nil
        let mark = textEdit.mark
        guard case .text(let text, _, _) = mark.kind else { return }
        let isEmpty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if let index = shot?.markup.marks.firstIndex(where: { $0.id == mark.id }) {
            if isEmpty {
                edit { $0.markup.marks.remove(at: index) }
                selectedMark = nil
            } else {
                edit { $0.markup.marks[index].kind = mark.kind }
                selectedMark = mark.id
            }
        } else if !isEmpty {
            edit { $0.markup.marks.append(mark) }
            selectedMark = mark.id
        }
        // The Text tool types one mark and goes back to Select (spec 24, story 48).
        if tool == .text, !isToolLocked {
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
        // While cropping, the canvas draws the whole image and the crop is the box being drawn,
        // not an offset to add to the point.
        guard !isCropping, let crop = shot?.crop else { return mapped }
        return CGPoint(x: mapped.x + crop.minX, y: mapped.y + crop.minY)
    }

    /// Changes the style the swatch shows: the selected mark's, and its tool's next mark's
    /// (spec 24, stories 60-61). A text mark's weight is its size, so choosing one rescales the
    /// letters and the box with them (story 53).
    func restyle(_ change: (inout Mark.Style) -> Void) {
        let previous = style
        var style = previous
        change(&style)
        guard style != previous else { return }
        // The tool remembers how it drew, so the next mark of its kind looks like this one.
        styles[styleTool] = style
        guard let selectedMark,
              let index = shot?.markup.marks.firstIndex(where: { $0.id == selectedMark })
        else { return }
        let isRemeasured = style.weight != previous.weight || style.filled != previous.filled
        // Only a new weight sets the size. A Fill change keeps the size the mark's handle chose,
        // and re-measures just the box, for the label's room (spec 24, stories 53, 309).
        let weightFontSize = style.weight != previous.weight
            ? MarkupText.fontSize(for: style.weight)
            : nil
        edit { shot in
            shot.markup.marks[index].style = style
            guard isRemeasured,
                  case .text(let text, let frame, let markFontSize) = shot.markup.marks[index].kind
            else { return }
            let fontSize = weightFontSize ?? markFontSize
            shot.markup.marks[index].kind = .text(
                text: text,
                frame: MarkupText.frame(
                    for: text,
                    fontSize: fontSize,
                    at: frame.origin,
                    filled: style.filled
                ),
                fontSize: fontSize
            )
        }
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
        // stack before the one being undone: `⌘Z` in the Comment undoes the run just typed, and
        // the field shows what `refresh` reads back.
        writeComment()
        // While the box is drawn, `⌘Z` undoes the Comment's typing and nothing else: the box is not
        // on the stack until Apply, so a Markup or crop step underneath it would leave the two out
        // of step (spec 24, stories 63, 68, 76).
        guard isCropping ? session.isCommentUndoTop : session.undoManager.canUndo else { return }
        session.undoManager.undo()
        refresh()
    }

    /// `⇧⌘Z`: the same stack, forwards.
    func redo() {
        guard !isLeaving, !isEnded else { return }
        writeComment()
        // A Comment that landed just now is a new change, and it took the redo away. Under a crop
        // box the same rule as `⌘Z` holds: only the Comment's typing comes forward.
        guard isCropping ? session.isCommentRedoTop : session.undoManager.canRedo else { return }
        session.undoManager.redo()
        refresh()
    }

    /// Re-capture (saved Shots only): the sheet leaves the stage while the normal capture runs,
    /// and comes back on its screen with the new image, in the same state (spec 24, Re-capture).
    func recapture() {
        guard phase == .editing, !isNewShot, !isLeaving, !isEnded, !isHidden,
              let captureAgain else { return }
        finishText()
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
        // A mark an undo took away cannot go on being typed into; one the session has not filed
        // yet is not the Shot's to lose.
        if let textEdit, !textEdit.isNew,
           shot?.markup.marks.contains(where: { $0.id == textEdit.mark.id }) != true {
            self.textEdit = nil
        }
        if let selectedMark, shot?.markup.marks.contains(where: { $0.id == selectedMark }) != true {
            self.selectedMark = nil
        }
        // Only a Re-capture swaps the capture: a mark's undo is drawn from the Markup itself.
        if shot?.original != loadedOriginal {
            load()
        }
    }

    /// Copy: the Shot as the editor shows it, without closing the editor (spec 24, story 41), as
    /// the Copy + Save and Copy + Discard buttons and `⌘C` run it.
    ///
    /// The copy it starts is handed back, so a caller that is about to let the Shot's folder go can
    /// wait for it: a copy renders from that folder.
    @discardableResult
    func copy() -> Task<Void, Never>? {
        // A sheet still arriving copies too: `⌘C` runs Copy and Save, and the copy must not be
        // the one thing the flight swallows.
        guard !isLeaving, !isEnded else { return nil }
        // A mark being typed in lands first: what is copied is what is shown.
        finishText()
        // A Comment typed in the last 300 ms is still on its way to the Store, and Copy reads the
        // Shot from the Store: the pending write lands first, so what is copied is what is shown.
        writeComment()
        return Task { await copyAsShown() }
    }

    /// Copies the Shot as the editor shows it and puts up the pill that says whether it landed.
    private func copyAsShown() async {
        do {
            try await store.copy(shotID)
        } catch {
            report(error, doing: "copy Shot \(shotID.uuidString)")
            stage.showCopyNotice(CopyTarget.image.notice(didCopy: false), on: screen)
            return
        }
        stage.showCopyNotice(CopyTarget.image.notice(didCopy: true), on: screen)
    }

    /// Copy + Save, and `⌘C`: Copy the Shot as the editor shows it, then Save, so the sheet files
    /// the Shot and leaves as Save does (spec 24, stories 41, 68).
    func copyAndDone() {
        guard !isLeaving, !isEnded else { return }
        // Save applies the box first, so Copy copies what Save files and not what it replaces.
        applyCrop()
        copy()
        done()
    }

    /// Copy + Discard, a new Shot only: Copy the Shot as the editor shows it, then discard it.
    ///
    /// The sheet leaves at once, and the Shot's folder goes only once the copy has read it, because
    /// a copy renders from that folder. A copy that fails still discards, since discarding is what
    /// was asked for; the pill then says the copy did not land.
    func copyAndDiscard() {
        guard isNewShot, let copy = copy() else { return }
        // A sheet still arriving drops without the flight, as Discard does: the sheet is on its way
        // out now, and only the folder waits.
        if phase == .editing {
            startLeaving(.discarding)
        } else {
            end()
        }
        Task {
            await copy.value
            endSession(.discard)
        }
    }

    // MARK: - Ending

    /// `⌘↩`, and the Save button: a new Shot is filed into the chosen Slot, a saved one keeps
    /// its place, and the sheet flies into the Menu bar icon. A crop box still being drawn is
    /// applied first, so Save never loses it (spec 24, story 68).
    func done() {
        guard !isLeaving, !isEnded else { return }
        applyCrop()
        finishText()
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
        finishText()
        discardShot()
        endSession(.discard)
        // A sheet still arriving drops without the flight, so the Shot is gone at once.
        if phase == .editing {
            startLeaving(.discarding)
        } else {
            end()
        }
    }

    /// Save without a flight, for a Capture or palette Hotkey pressed while the editor is open
    /// (spec 24, story 45): the Shot is filed at once, so what follows starts over an empty
    /// stage and never loses an edit.
    func finishAtOnce() {
        guard !isEnded else { return }
        if phase == .opening || phase == .editing {
            // The Hotkey acts as Save, which applies the crop box first (spec 24, story 68).
            applyCrop()
            file()
            endSession(.done(intoSlot: chosenSlot))
        }
        end()
    }

    /// Quit with the sheet still open: the Comment being typed lands, and the session ends as
    /// itself, so a Re-capture's old image goes now instead of waiting for the next launch's
    /// cleanup (spec 24, story 150). Awaited, so the write on quit sees the Comment.
    func finishForQuit() async {
        guard !isEnded else { return }
        writeComment()
        do {
            try await session.end(.quit)
        } catch {
            report(error, doing: "end the Shot's edit")
        }
        end()
    }

    /// Save's Store change, at the action: the Shot leaves the Preview's hands now, so a crash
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

    /// Whether the text the keys would type into holds a selection: the Comment's text view, or a
    /// mark's field, with letters picked out. Those letters are its own `⌘C`'s.
    private var hasSelectedText: Bool {
        guard let field = NSApp.keyWindow?.firstResponder as? NSTextView else { return false }
        return field.selectedRange().length > 0
    }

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
        // `⌘C` copies the Shot and closes the editor, the Comment in it as the sheet shows it:
        // a text being typed in keeps `⌘C` while it has a selection, as it keeps `⌘Z`
        // (spec 24, stories 41, 68).
        if flags == .command, event.keyCode == UInt16(kVK_ANSI_C) {
            let state = EditorKeyState(hasSelectedText: hasSelectedText)
            guard EditorKeyRules.action(for: .copy, in: state) == .copyAndDone else { return false }
            copyAndDone()
            return true
        }
        // `⌘Z` and `⇧⌘Z` are the session's one stack, in the Comment too: its typing reaches that
        // stack as its own steps, so one stack undoes the typing, the Markup and the crop alike
        // (spec 24, Undo).
        if event.keyCode == UInt16(kVK_ANSI_Z), flags == .command || flags == [.command, .shift] {
            // A mark being typed in is not on the stack until the typing ends, so the field keeps
            // `⌘Z` for the letters typed into it (spec 24, stories 53, 59).
            guard textEdit == nil else { return false }
            // While the box is drawn, `⌘Z` belongs to nothing but the Comment's typing: the box is
            // not on the stack until Apply, and undoing an earlier change under it would leave the
            // two out of step. The Comment keeps `⌘Z` as it does outside Crop mode (spec 24,
            // stories 63, 68, 76).
            guard !isCropping || isCommentFocused else { return true }
            if flags == .command {
                undo()
            } else {
                redo()
            }
            return true
        }
        // While a mark is being typed in, `↩` and `Esc` finish it and `Tab` stays in the text: no
        // key that belongs to the typing picks a tool, deletes the mark or nudges it
        // (spec 24, stories 59).
        if textEdit != nil, !isCommentFocused, flags.isEmpty {
            switch Int(event.keyCode) {
            case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Escape:
                finishText()
                return true
            case kVK_Tab:
                return true
            default:
                break
            }
        }
        // `↩` applies the crop, which is the box's key in the row (spec 24, story 68).
        if flags.isEmpty, event.keyCode == UInt16(kVK_Return)
            || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
            guard !isCommentFocused else { return false }
            if isCropping {
                applyCrop()
                return true
            }
            guard phase == .editing, let selected = selectedMarkValue,
                  case .text = selected.kind
            else { return false }
            editText(selected)
            return true
        }
        if flags.isEmpty, event.keyCode == UInt16(kVK_Tab) {
            isCommentFocused.toggle()
            return true
        }
        // `Esc` leaves the Comment, then cancels the crop, then deselects the mark, and otherwise
        // puts a drawing tool back to Select (spec 24, story 63).
        if flags.isEmpty, event.keyCode == UInt16(kVK_Escape) {
            if isCommentFocused {
                isCommentFocused = false
                return true
            }
            guard phase == .editing else { return false }
            if isCropping {
                cancelCrop()
                return true
            }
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
        // Comment does not have the keys and nothing is being typed, and each press is one edit
        // (spec 24, stories 57-58).
        if !isCommentFocused, textEdit == nil, phase == .editing {
            if event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
               let direction = Self.nudgeDirection(event.keyCode) {
                return nudge(by: direction, far: flags.contains(.shift))
            }
            if flags.isEmpty, event.keyCode == UInt16(kVK_Delete) {
                return deleteSelectedMark()
            }
        }
        // The tools are on the left hand, and they are letters: the Comment keeps its typing, and
        // so does a mark being typed in, and the crop box takes no tool but its own
        // (spec 24, stories 47, 67).
        if flags.isEmpty, !isCropping, !isCommentFocused, textEdit == nil, phase == .editing,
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
        // A crop drag's end is lost with the mouse too: the next press takes hold of the box
        // afresh (spec 24, story 67).
        cropDrag = nil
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
