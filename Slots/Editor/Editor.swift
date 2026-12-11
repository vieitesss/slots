import AppKit
import Carbon.HIToolbox
import Observation
import SlotsKit
import SwiftUI

@MainActor
@Observable
final class Editor {
    enum Phase: Equatable {
        case opening
        case editing
        case filing
        case discarding
    }

    private static let minimumPixels = 2000

    let shotID: Shot.ID
    let handover: EditorHandover
    let isNewShot: Bool

    private(set) var phase = Phase.opening
    private(set) var morph: CGFloat = 0
    private(set) var glassOpacity: CGFloat = 1
    private(set) var shotOpacity: CGFloat = 1
    private(set) var panesOpacity: CGFloat = 0
    private(set) var image: CGImage?
    private(set) var chosenSlot: Int
    private(set) var comment: String
    var isCommentFocused = false
    private(set) var isRecaptured = false
    private(set) var qr: [QRPayload] = []
    private(set) var tool = MarkupTool.select
    private(set) var isToolLocked = false
    private(set) var selectedMark: Mark.ID?
    private(set) var draft: MarkupDraft?
    private enum MarkGesture {
        case move(id: Mark.ID, from: Mark.Kind, grabbed: CGPoint)
        case resize(id: Mark.ID, from: Mark.Kind, grip: MarkupEditing.Grip, filled: Bool)
    }
    private var gesture: MarkGesture?
    private enum CropDrag {
        case grip(CropBox.Grip, from: CGRect)
        case move(from: CGRect, grabbed: CGPoint)
        case newBox(anchor: CGPoint)
    }
    private(set) var cropBox: CGRect?
    private var cropDrag: CropDrag?
    private(set) var previewMark: Mark?
    private var isDragging = false
    private(set) var styles = MarkupTool.defaultStyles
    private(set) var lastDrawingTool = MarkupTool.rectangle

    var captureAgain: ((@escaping @MainActor (ScreenCapture.Captured?) -> Void) -> Void)?

    var iconFrame: (() -> NSRect?)?
    var onFiling: (() -> Void)?
    var onEnd: (() -> Void)?

    private let store: Store
    private let stage: Stage
    private let owner = Stage.Owner()
    private let session: EditSession
    private let screen: NSScreen
    private var timer: Timer?
    private var commentWrite: Task<Void, Never>?
    private var qrRead: Task<Void, Never>?
    private static let commentWriteDelay = Duration.milliseconds(300)
    private var takesMouse = false
    private var isEnded = false
    private var isHidden = false
    private var loadGeneration = 0
    private var loadedOriginal: String?
    private var flight = 0

    init(store: Store, stage: Stage, shot: Shot.ID, handover: EditorHandover) {
        self.store = store
        self.stage = stage
        self.shotID = shot
        self.handover = handover
        self.screen = handover.screen
        self.session = EditSession(shot: shot, store: store)
        self.isNewShot = store.library.pendingShot == shot
        self.chosenSlot = store.library.currentSlot
        self.comment = store.shots[shot]?.comment ?? ""
        owner.onEvicted = { [weak self] in self?.finishAtOnce() }
    }

    private var isLeaving: Bool { phase == .filing || phase == .discarding }

    func open() {
        pollPointer()
        showSheet()
        load()
        startPolling()

        let flight = self.flight
        Task { @MainActor in
            guard flight == self.flight else { return }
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

    private func showSheet() {
        isHidden = false
        stage.present(owner, on: screen, keyHandler: { [weak self] event in
            self?.handleKey(event) ?? false
        }, content: { [weak self] screen in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(EditorSheet(editor: self, screen: screen))
        })
        stage.makeKey(on: screen, owner: owner)
    }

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
        readQRCodes()
    }

    /// Reads the QR codes in the Shot's own image, not the crop or the Markup, off the main thread.
    /// The Store keeps what it read, so a Re-capture is the only read that costs a decode.
    private func readQRCodes() {
        qrRead?.cancel()
        qr = []
        qrRead = Task {
            do {
                let payloads = try await store.qrPayloads(for: shotID)
                guard !Task.isCancelled else { return }
                qr = payloads
            } catch {
                // A read that was replaced belongs to an editor that has moved on, so its failure is
                // not worth reporting.
                guard !Task.isCancelled else { return }
                report(error, doing: "read the QR codes in this Shot")
            }
        }
    }

    /// The code's link opens in the browser; its text goes to the pasteboard. Neither saves, discards
    /// or closes the editor.
    func useQR(_ payload: QRPayload) {
        QRAction.perform(payload, store: store, stage: stage, on: screen)
    }


    var frames: EditorFrames {
        EditorLayout.frames(
            shotPoints: shotPoints,
            comment: comment,
            on: EditorScreen(screen),
            cropping: isCropping
        )
    }

    var isCropping: Bool { cropBox != nil }

    var shotPoints: CGSize {
        guard let shot, shot.scale > 0 else { return .zero }
        if isCropping { return imagePoints }
        return shot.crop?.size ?? imagePoints
    }

    var canvasCrop: CGRect? { isCropping ? nil : shot?.crop }

    var cropBoxRect: CGRect? {
        guard let cropBox else { return nil }
        return MarkupDraft.viewRect(
            cropBox,
            viewSize: frames.shot.size,
            crop: nil,
            shotPoints: imagePoints
        )
    }

    var imagePoints: CGSize {
        guard let shot, shot.scale > 0 else { return .zero }
        return CGSize(
            width: shot.pixelSize.width / shot.scale,
            height: shot.pixelSize.height / shot.scale
        )
    }

    private func stagePoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - screen.frame.minX, y: screen.frame.maxY - point.y)
    }

    var shot: Shot? { store.shots[shotID] }
    var currentSlot: Int { store.library.currentSlot }

    func slotLabel(_ slot: Int) -> String {
        store.library.slots[slot - 1].name ?? "Slot \(slot)"
    }

    var savedSlotLabel: String? {
        guard !isNewShot,
              let index = store.library.slots.firstIndex(where: { $0.shots.contains(shotID) })
        else { return nil }
        return slotLabel(index + 1)
    }

    var controlRowStyle: EditorLayout.ControlRowStyle {
        guard !isCropping else { return .full }
        let items = EditorLayout.ControlRowItems(
            slotLabels: (1...Library.slotCount).map(slotLabel),
            currentSlot: currentSlot,
            chosenSlot: chosenSlot,
            savedSlotLabel: savedSlotLabel,
            isNew: isNewShot,
            isRecaptured: isRecaptured,
            qr: qr
        )
        return EditorLayout.controlRowStyle(fitting: frames.controls.width, for: items)
    }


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

    private func writeComment() {
        commentWrite?.cancel()
        commentWrite = nil
        session.editComment { $0.comment = comment }
        isRecaptured = session.isRecaptured
    }

    private func edit(_ change: (inout Shot) -> Void) {
        session.edit(change)
        isRecaptured = session.isRecaptured
    }

    private var cropImage: CGRect { CGRect(origin: .zero, size: imagePoints) }

    private func startCrop() {
        draft = nil
        gesture = nil
        previewMark = nil
        selectedMark = nil
        isToolLocked = false
        tool = .crop
        cropDrag = nil
        cropBox = shot?.crop ?? cropImage
    }

    func dragCrop(to point: CGPoint) {
        guard phase == .editing, let box = cropBox else { return }
        let image = cropImage
        let point = MarkupDraft.imagePoint(
            point,
            viewSize: frames.shot.size,
            imagePoints: imagePoints
        )
        if cropDrag == nil {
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
            if let drawn = CropBox.drawn(from: anchor, to: point, in: image) {
                cropBox = drawn
            }
        case nil:
            break
        }
    }

    func endCropDrag() {
        cropDrag = nil
    }

    func applyCrop() {
        guard phase == .editing, let box = cropBox else { return }
        let crop = CropBox.crop(for: box, in: cropImage)
        leaveCrop()
        edit { $0.crop = crop }
    }

    func cancelCrop() {
        guard isCropping else { return }
        leaveCrop()
    }

    func resetCrop() {
        guard isCropping else { return }
        cropDrag = nil
        cropBox = cropImage
    }

    private func leaveCrop() {
        cropBox = nil
        cropDrag = nil
        tool = .select
        isToolLocked = false
    }


    func style(for tool: MarkupTool) -> Mark.Style {
        styles[tool] ?? tool.defaultStyle
    }

    var styleTool: MarkupTool {
        selectedMarkValue.map { MarkupTool.tool(for: $0.kind) }
            ?? (tool.isDrawing ? tool : lastDrawingTool)
    }

    var style: Mark.Style {
        selectedMarkValue?.style ?? style(for: styleTool)
    }

    var selectedMarkValue: Mark? {
        guard let selectedMark else { return nil }
        return shot?.markup.marks.first { $0.id == selectedMark }
    }

    var draftMark: Mark? {
        guard let draft, let kind = draft.kind else { return nil }
        return Mark(kind: kind, style: style(for: draft.tool))
    }

    struct TextEdit: Equatable {
        var mark: Mark
        let isNew: Bool
    }

    private(set) var textEdit: TextEdit?

    var editingText: Mark? { textEdit?.mark }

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

    private var canvasScale: CGFloat {
        sheetScale > 0 ? 1 / sheetScale : 1
    }

    var textEditFontSize: CGFloat {
        guard let textEdit, case .text(_, _, let fontSize) = textEdit.mark.kind else { return 0 }
        return fontSize * canvasScale
    }

    var textEditInset: CGFloat {
        MarkupText.textInset(filled: textEdit?.mark.style.filled ?? false) * canvasScale
    }

    var textEditCornerRadius: CGFloat {
        MarkupText.labelCornerRadius * canvasScale
    }

    var shownMarkup: Markup {
        var markup = MarkupEditing.shown(shot?.markup ?? Markup(), with: previewMark)
        guard let textEdit, !textEdit.isNew else { return markup }
        markup.marks.removeAll { $0.id == textEdit.mark.id }
        return markup
    }

    var shownSelectedMark: Mark? {
        editingText ?? previewMark ?? selectedMarkValue
    }

    var showsHandles: Bool {
        phase == .editing && tool == .select && textEdit == nil
    }

    private var sheetScale: CGFloat {
        let width = frames.shot.width
        return width > 0 && shotPoints.width > 0 ? shotPoints.width / width : 1
    }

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

    private func stageRect(_ rect: CGRect) -> CGRect {
        guard let view = MarkupDraft.viewRect(
            rect,
            viewSize: frames.shot.size,
            crop: shot?.crop,
            shotPoints: shotPoints
        ) else { return frames.shot }
        return view.offsetBy(dx: frames.shot.minX, dy: frames.shot.minY)
    }

    func pick(_ tool: MarkupTool) {
        guard phase == .editing else { return }
        finishText()
        if tool == .crop {
            guard !isCropping else { return }
            startCrop()
            return
        }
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
            selectedMark = nil
        }
        draft = nil
        gesture = nil
        previewMark = nil
    }

    func dragMark(to point: CGPoint, shift: Bool) {
        guard phase == .editing, !isCropping else { return }
        let isFirst = !isDragging
        if isFirst {
            isDragging = true
            takeKeys()
            finishText()
        }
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
            if let last = draft.path.last,
               hypot(point.x - last.x, point.y - last.y) >= MarkupDraft.strokeStep {
                draft.path.append(point)
            }
        } else {
            draft.path = [draft.path[0], point]
        }
        self.draft = draft
    }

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

    private func show(id: Mark.ID, kind: Mark.Kind) {
        guard let mark = shot?.markup.marks.first(where: { $0.id == id }) else { return }
        previewMark = Mark(id: id, kind: kind, style: mark.style)
    }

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

    private var lastPress: (time: TimeInterval, point: CGPoint)?
    private static let doubleClickSlop: CGFloat = 3

    private func isSecondClick(at point: CGPoint) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        defer { lastPress = (now, point) }
        guard let lastPress else { return false }
        return now - lastPress.time <= NSEvent.doubleClickInterval
            && hypot(point.x - lastPress.point.x, point.y - lastPress.point.y)
                <= Self.doubleClickSlop * sheetScale
    }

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

    private func editText(_ mark: Mark) {
        guard phase == .editing, case .text = mark.kind else { return }
        textEdit = TextEdit(mark: mark, isNew: false)
        selectedMark = mark.id
    }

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
        if tool == .text, !isToolLocked {
            tool = .select
        }
    }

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

    func deleteSelectedMark() -> Bool {
        guard phase == .editing, let selectedMark, selectedMarkValue != nil else { return false }
        edit { $0.markup.marks.removeAll { $0.id == selectedMark } }
        self.selectedMark = nil
        return true
    }

    private func imagePoint(_ point: CGPoint) -> CGPoint {
        let mapped = MarkupDraft.imagePoint(
            point,
            viewSize: frames.shot.size,
            imagePoints: shotPoints
        )
        guard !isCropping, let crop = shot?.crop else { return mapped }
        return CGPoint(x: mapped.x + crop.minX, y: mapped.y + crop.minY)
    }

    func restyle(_ change: (inout Mark.Style) -> Void) {
        let previous = style
        var style = previous
        change(&style)
        guard style != previous else { return }
        styles[styleTool] = style
        guard let selectedMark,
              let index = shot?.markup.marks.firstIndex(where: { $0.id == selectedMark })
        else { return }
        let isRemeasured = style.weight != previous.weight || style.filled != previous.filled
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

    func pick(_ slot: Int) {
        guard phase == .editing, isNewShot, (1...Library.slotCount).contains(slot) else { return }
        chosenSlot = slot
    }

    func undo() {
        guard !isLeaving, !isEnded else { return }
        writeComment()
        guard isCropping ? session.isCommentUndoTop : session.undoManager.canUndo else { return }
        session.undoManager.undo()
        refresh()
    }

    func redo() {
        guard !isLeaving, !isEnded else { return }
        writeComment()
        guard isCropping ? session.isCommentRedoTop : session.undoManager.canRedo else { return }
        session.undoManager.redo()
        refresh()
    }

    func recapture() {
        guard phase == .editing, !isNewShot, !isLeaving, !isEnded, !isHidden,
              let captureAgain else { return }
        finishText()
        writeComment()
        releaseMouse()
        isHidden = true
        stage.release(owner)
        captureAgain { [weak self] captured in
            self?.recaptured(captured)
        }
    }

    private func recaptured(_ captured: ScreenCapture.Captured?) {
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

    private func refresh() {
        comment = shot?.comment ?? ""
        isRecaptured = session.isRecaptured
        draft = nil
        gesture = nil
        previewMark = nil
        if let textEdit, !textEdit.isNew,
           shot?.markup.marks.contains(where: { $0.id == textEdit.mark.id }) != true {
            self.textEdit = nil
        }
        if let selectedMark, shot?.markup.marks.contains(where: { $0.id == selectedMark }) != true {
            self.selectedMark = nil
        }
        if shot?.original != loadedOriginal {
            load()
        }
    }

    @discardableResult
    func copy() -> Task<Void, Never>? {
        guard !isLeaving, !isEnded else { return nil }
        finishText()
        writeComment()
        return Task { await copyAsShown() }
    }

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

    func copyAndDone() {
        guard !isLeaving, !isEnded else { return }
        applyCrop()
        copy()
        done()
    }

    func copyAndDiscard() {
        guard isNewShot, let copy = copy() else { return }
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


    func done() {
        guard !isLeaving, !isEnded else { return }
        applyCrop()
        finishText()
        file()
        endSession(.done(intoSlot: chosenSlot))
        if phase == .editing {
            startLeaving(.filing)
        } else {
            end()
        }
    }

    func discard() {
        guard isNewShot, !isLeaving, !isEnded else { return }
        finishText()
        discardShot()
        endSession(.discard)
        if phase == .editing {
            startLeaving(.discarding)
        } else {
            end()
        }
    }

    func finishAtOnce() {
        guard !isEnded else { return }
        if phase == .opening || phase == .editing {
            applyCrop()
            file()
            endSession(.done(intoSlot: chosenSlot))
        }
        end()
    }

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

    private func file() {
        guard isNewShot else { return }
        do {
            try store.filePendingShot(into: chosenSlot)
        } catch {
            report(error, doing: "file Shot \(shotID.uuidString)")
        }
    }

    private func discardShot() {
        do {
            try store.discardPendingShot()
        } catch {
            report(error, doing: "discard Shot \(shotID.uuidString)")
        }
    }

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

    private enum Landing {
        case resting
        case gone
    }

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

    private func end() {
        guard !isEnded else { return }
        isEnded = true
        flight += 1
        commentWrite?.cancel()
        commentWrite = nil
        stopPolling()
        releaseMouse()
        stage.clear(owner)
        onEnd?()
    }


    private var hasSelectedText: Bool {
        guard let field = NSApp.keyWindow?.firstResponder as? NSTextView else { return false }
        return field.selectedRange().length > 0
    }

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
            guard isNewShot else { return false }
            discard()
            return true
        }
        if flags == .command,
           let characters = event.charactersIgnoringModifiers,
           let slot = Int(characters), (1...Library.slotCount).contains(slot) {
            guard isNewShot else { return false }
            pick(slot)
            return true
        }
        if flags == .command, event.keyCode == UInt16(kVK_ANSI_C) {
            let state = EditorKeyState(hasSelectedText: hasSelectedText)
            guard EditorKeyRules.action(for: .copy, in: state) == .copyAndDone else { return false }
            copyAndDone()
            return true
        }
        if event.keyCode == UInt16(kVK_ANSI_Z), flags == .command || flags == [.command, .shift] {
            guard textEdit == nil else { return false }
            guard !isCropping || isCommentFocused else { return true }
            if flags == .command {
                undo()
            } else {
                redo()
            }
            return true
        }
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
        if !isCommentFocused, textEdit == nil, phase == .editing {
            if event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
               let direction = Self.nudgeDirection(event.keyCode) {
                return nudge(by: direction, far: flags.contains(.shift))
            }
            if flags.isEmpty, event.keyCode == UInt16(kVK_Delete) {
                return deleteSelectedMark()
            }
        }
        if flags.isEmpty, !isCropping, !isCommentFocused, textEdit == nil, phase == .editing,
           let character = event.charactersIgnoringModifiers?.first,
           let tool = MarkupTool.tool(for: character) {
            pick(tool)
            return true
        }
        return false
    }

    func takeKeys() {
        stage.makeKey(on: screen, owner: owner)
    }

    private static func nudgeDirection(_ keyCode: UInt16) -> CGVector? {
        switch Int(keyCode) {
        case kVK_LeftArrow: CGVector(dx: -1, dy: 0)
        case kVK_RightArrow: CGVector(dx: 1, dy: 0)
        case kVK_UpArrow: CGVector(dx: 0, dy: -1)
        case kVK_DownArrow: CGVector(dx: 0, dy: 1)
        default: nil
        }
    }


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

    private func pollPointer() {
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

    private func releaseMouse() {
        draft = nil
        gesture = nil
        previewMark = nil
        isDragging = false
        cropDrag = nil
        guard takesMouse else { return }
        takesMouse = false
        stage.takeMouse(false, on: screen, owner: owner)
    }

    private func report(_ error: any Error, doing action: String) {
        FileHandle.standardError.write(Data("Slots could not \(action): \(error)\n".utf8))
    }
}
