import AppKit
import Observation
import SlotsKit
import SwiftUI
import UniformTypeIdentifiers

/// Where a Shot came from: the screen it was captured on and the rect it covered, in
/// AppKit's screen space. The card flies the Shot from here into its corner.
struct PreviewOrigin {
    let screen: NSScreen
    let rect: NSRect
}

/// The Preview: the glass card that shows a just-captured Shot, files it into a Slot
/// after a countdown, and never takes focus (ADR 0006).
///
/// The card files its Shot into the Current Slot after five seconds. Hovering pauses
/// the countdown, and while the pointer is over the card the keys it answers to are
/// registered with Carbon, so Slots never has to activate or take focus for them.
@MainActor
@Observable
final class Preview {
    /// The card's size in points. `PreviewCard` draws at this size and the Preview
    /// takes the mouse over this rect, so the two read it from one place.
    static let size = PreviewCard.size
    /// How far the card sits from the screen's visible top-right corner.
    static let margin = PreviewCard.margin
    /// The countdown is fixed in v1.
    static let duration: TimeInterval = 5
    /// How often the countdown advances and the pointer is read.
    static let tick: TimeInterval = 1 / 30
    /// The longest side of the image the card draws.
    private static let thumbnailPixels = 1000

    /// What the card is doing, which decides the flight it is on (spec 24, Motion).
    enum Phase: Equatable {
        /// On its way from where the Shot was captured to the Preview corner.
        case arriving
        /// Resting in the corner, its countdown running.
        case resting
        /// On its way into the Menu bar icon: the Store has the Shot already.
        case filing
        /// Dropping away: the Shot is gone.
        case discarding
    }

    /// The Shot the card shows, while it shows one.
    private(set) var shot: Shot.ID?
    /// The screen and rect the Shot came from, which is where its flight starts.
    private(set) var origin: PreviewOrigin?
    private(set) var image: CGImage?
    /// What is left of the countdown, from 1 down to 0.
    private(set) var progress = 1.0
    private(set) var isHovering = false

    private(set) var phase = Phase.resting
    /// How far the card's flight has got, from 0 where it starts to 1 where it lands.
    /// `Morph` blends the card's position, size, and corner radius from this one value.
    private(set) var morph: CGFloat = 1
    /// How solid each surface of the card is: the glass fades in around the arriving Shot,
    /// and the glass, the Shot, and the panes fade out before the card leaves.
    private(set) var glassOpacity: CGFloat = 1
    private(set) var shotOpacity: CGFloat = 1
    private(set) var panesOpacity: CGFloat = 1

    /// The Menu bar icon's frame in AppKit's screen space, which is where a filed Shot
    /// flies. The AppDelegate's status item is the icon.
    var iconFrame: (() -> NSRect?)?
    /// Runs when a filed Shot is on its way to the icon, so the icon can show the tray
    /// glyph while it lands.
    var onFiling: (() -> Void)?

    /// Runs when the Shot's image or the Comment button is clicked: the editor takes the Shot
    /// over from here, starting from where the card and its Shot are. The flag says whether
    /// the editor opens with its Comment taking the keys.
    var onOpenEditor: ((Shot.ID, EditorHandover, Bool) -> Void)?

    /// The Slot a file-now goes to, and the one the card's Slot strip marks.
    var currentSlot: Int { store.library.currentSlot }

    private let store: Store
    private let stage: Stage
    /// The card's claim on the stage. Another surface taking the stage ends the card the
    /// way a capture replacing it does: the Shot is filed at once, with no flight.
    private let owner = Stage.Owner()
    private let hotkeys = PreviewHotkeys()
    private var timer: Timer?
    /// Whether a copy is on its way: a second Copy waits for the first one, because
    /// two copies of the same Shot cannot both be the one that files it.
    private var isCopying = false
    private var remaining = Preview.duration
    private var lastTick = Date.now
    /// Which flight is the newest: a flight only lands if none has replaced it.
    private var flight = 0
    /// The file a drag-out hands to another app. Written with the card, because a drag
    /// has to produce its file the moment it starts.
    private var dragFile: URL?

    init(store: Store, stage: Stage) {
        self.store = store
        self.stage = stage
        hotkeys.onFile = { [weak self] in self?.fileNow() }
        hotkeys.onCopy = { [weak self] in self?.copyAndFile() }
        hotkeys.onSlot = { [weak self] slot in self?.file(into: slot) }
        owner.onEvicted = { [weak self] in self?.evicted() }
    }

    /// The card's frame on a screen, in AppKit's screen space.
    static func frame(on screen: NSScreen) -> NSRect {
        let visible = screen.visibleFrame
        return NSRect(
            x: visible.maxX - margin - size.width,
            y: visible.maxY - margin - size.height,
            width: size.width,
            height: size.height
        )
    }

    /// The Shot's frame inside the card, in AppKit's screen space: the card's padding in from
    /// its top-left corner, at the size the card draws the image.
    private static func shotFrame(on screen: NSScreen) -> NSRect {
        let card = frame(on: screen)
        // The card's padding, read off the two sizes it draws with: the Shot is inset by the
        // same amount on each side of the card.
        let padding = (size.width - PreviewCard.imageSize.width) / 2
        return NSRect(
            x: card.minX + padding,
            y: card.minY + padding,
            width: PreviewCard.imageSize.width,
            height: PreviewCard.imageSize.height
        )
    }

    /// A rect in AppKit's screen space, in the stage's coordinates: the top-left corner of
    /// the screen is (0, 0) and y grows down.
    private static func stageFrame(_ rect: NSRect, on screen: NSScreen) -> CGRect {
        CGRect(
            x: rect.minX - screen.frame.minX,
            y: screen.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    // MARK: - Showing

    /// Shows `shot` in the card on its own screen, replacing whatever the card showed.
    ///
    /// The Store has already filed an earlier pending Shot by the time a second capture
    /// is written, so a card that is already up simply goes.
    func show(_ shot: Shot.ID, from origin: PreviewOrigin) {
        dismiss()
        self.shot = shot
        self.origin = origin
        remaining = Self.duration
        lastTick = .now
        // The card is drawn where the Shot was captured, then flies to the corner.
        phase = .arriving
        morph = 0
        glassOpacity = 0
        shotOpacity = 1
        panesOpacity = 0
        stage.present(owner, on: origin.screen) { [weak self] screen in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(PreviewCard(preview: self, screen: screen))
        }
        arrive()
        load(shot)
        startTimer()
    }

    /// The card's image, and the file a drag-out hands over.
    private func load(_ shot: Shot.ID) {
        Task {
            do {
                let image = try await store.thumbnail(for: shot, maxPixelSize: Self.thumbnailPixels)
                guard self.shot == shot else { return }
                self.image = image
            } catch {
                guard self.shot == shot else { return }
                report(error, doing: "show the captured Shot")
            }
        }
        Task {
            do {
                let file = try await store.copyFiles(for: shot).first
                guard self.shot == shot else { return }
                dragFile = file
            } catch {
                guard self.shot == shot else { return }
                report(error, doing: "prepare the captured Shot")
            }
        }
    }

    // MARK: - Motion

    /// Capture to Preview (spec 24): the glass fades in around the Shot over 0.12 s, and
    /// the Shot and the glass fly from the captured rect to the corner on one spring.
    private func arrive() {
        let flight = beginFlight(.arriving)
        Task { @MainActor in
            guard flight == self.flight else { return }
            withAnimation(.easeOut(duration: 0.12)) { self.glassOpacity = 1 }
            // The panes arrive with the card rather than ahead of it.
            withAnimation(.easeOut(duration: 0.2).delay(0.35)) { self.panesOpacity = 1 }
            withAnimation(
                .spring(response: 0.46, dampingFraction: 0.86),
                completionCriteria: .logicallyComplete
            ) {
                self.morph = 1
            } completion: {
                self.landed(flight, in: .resting)
            }
        }
    }

    /// Preview into the Menu bar icon (spec 24: File). The panes go at once, and the Shot
    /// and the glass shrink into the icon and fade over the second half of the flight.
    private func flyToIcon() {
        let flight = beginFlight(.filing)
        onFiling?()
        Task { @MainActor in
            guard flight == self.flight else { return }
            withAnimation(.easeOut(duration: 0.1)) { self.panesOpacity = 0 }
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
        }
    }

    /// Discard (spec 24): the Shot drops, shrinks, and fades out, and the glass shrinks
    /// alongside it.
    private func flyAway() {
        let flight = beginFlight(.discarding)
        Task { @MainActor in
            guard flight == self.flight else { return }
            withAnimation(.easeIn(duration: 0.22)) {
                self.glassOpacity = 0
                self.shotOpacity = 0
                self.panesOpacity = 0
            }
            withAnimation(.easeIn(duration: 0.22), completionCriteria: .logicallyComplete) {
                self.morph = 1
            } completion: {
                self.landed(flight, in: .gone)
            }
        }
    }

    /// What a flight lands in: the card resting in the corner, or the stage emptied.
    private enum Landing {
        case resting
        case gone
    }

    /// Puts the card at the start of a flight and hands back that flight's number.
    ///
    /// The start is drawn before the flight animates: `morph` is reset here, in the turn
    /// of the action, and only animated in the turn after. Set together, SwiftUI merges
    /// the two and the card flies from wherever it last was.
    private func beginFlight(_ phase: Phase) -> Int {
        stopAnswering()
        self.phase = phase
        morph = 0
        flight += 1
        return flight
    }

    /// Ends a flight, unless a newer one has replaced it: a card emptied underneath a
    /// flight must not be emptied again when that flight's animation catches up.
    private func landed(_ flight: Int, in landing: Landing) {
        guard flight == self.flight else { return }
        switch landing {
        case .resting:
            phase = .resting
        case .gone:
            dismiss()
        }
    }

    // MARK: - Countdown

    private func startTimer() {
        // Any timer still running is replaced, never orphaned: a `Timer` scheduled on
        // the run loop keeps ticking after `self.timer` points somewhere else.
        pauseClock()
        let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in
            // The run loop runs this on the main thread, which is where `tick` belongs.
            MainActor.assumeIsolated { self?.tick() }
        }
        // Common modes, so the countdown keeps moving while a drag tracks the pointer.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard cardDisplayExists else {
            // The display the card was drawn on is gone, so the card, its mouse, and
            // its keys went with it. The Shot goes into the Current Slot rather than
            // being lost: only an explicit discard loses a Shot.
            fileNow()
            return
        }
        pollPointer()
        let now = Date.now
        let elapsed = now.timeIntervalSince(lastTick)
        lastTick = now
        guard !isHovering else { return }
        remaining -= elapsed
        progress = max(0, remaining / Self.duration)
        if remaining <= 0 {
            fileNow()
        }
    }

    /// Whether the display the card draws on is still connected.
    ///
    /// A display that goes away takes the card's panel with it, so the frame the
    /// pointer is read against is stale: hovering it would hold the countdown and the
    /// hover keys with no card anywhere.
    private var cardDisplayExists: Bool {
        guard let screen = origin?.screen else { return true }
        return NSScreen.screens.contains { $0.displayID == screen.displayID }
    }

    /// Hovering the card pauses the countdown, and it is also what lets the card take
    /// the mouse and the keys: everywhere else the click reaches the app underneath.
    private func pollPointer() {
        // A card in flight takes no mouse: it is not something to click while it moves,
        // and the app underneath keeps its own clicks until it lands.
        guard phase == .resting, let origin else { return }
        let hovering = Self.frame(on: origin.screen).contains(NSEvent.mouseLocation)
        guard hovering != isHovering else { return }
        if hovering {
            isHovering = true
            stage.takeMouse(true, on: origin.screen, owner: owner)
            hotkeys.register()
        } else {
            pointerLeftCard()
        }
    }

    /// The pointer left the card: the mouse and the keys go back to the app underneath.
    /// The card asks for this the moment the pointer exits, and the poll takes the same
    /// path when it is the one that notices.
    func pointerLeftCard() {
        guard isHovering else { return }
        isHovering = false
        stage.takeMouse(false, on: origin?.screen, owner: owner)
        hotkeys.unregister()
    }

    /// The card stops answering: its countdown pauses, and its keys and the mouse go home.
    /// The stage keeps drawing it until its flight lands.
    private func stopAnswering() {
        pauseClock()
        hotkeys.unregister()
        isHovering = false
        stage.takeMouse(false, on: origin?.screen, owner: owner)
    }

    private func stopClock() {
        pauseClock()
        hotkeys.unregister()
        isHovering = false
        remaining = Self.duration
        progress = 1
    }

    /// Stops the countdown but leaves the card and its keys alone: the Shot is not going
    /// anywhere until an action says so.
    private func pauseClock() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Actions

    /// Whether the card is on its way out: the Store already has the Shot's fate, so no
    /// action of the card runs a second time.
    private var isLeaving: Bool { phase == .filing || phase == .discarding }

    /// Hover + `⌘S`, and the end of the countdown: the Shot goes into the Current Slot.
    func fileNow() {
        file(into: nil)
    }

    /// Hover + `1`-`5`, the card's Slot strip, and file-now. The Slot becomes current.
    ///
    /// The Store files at the action, not when the flight lands: a crash mid-flight
    /// loses nothing.
    func file(into slot: Int?) {
        guard let shot, !isLeaving else { return }
        do {
            if let slot {
                try store.filePendingShot(into: slot)
            } else {
                try store.filePendingShot()
            }
        } catch {
            report(error, doing: "file Shot \(shot.uuidString)")
        }
        flyToIcon()
    }

    /// A capture replaces the card: the Shot it shows is filed at once, with no flight,
    /// so the capture starts over an empty stage (spec 24, story 25).
    func fileAtOnce() {
        guard let shot else { return }
        if !isLeaving {
            do {
                try store.filePendingShot()
            } catch {
                report(error, doing: "file Shot \(shot.uuidString)")
            }
        }
        dismiss()
    }

    /// Hover + `⌘C`, and the card's Copy button: copied so it can be pasted at once,
    /// and filed so it is still kept.
    func copyAndFile() {
        guard let shot, !isCopying, !isLeaving else { return }
        // The screen the card is on, which is where the pill says how the copy went: the card
        // leaves as the copy lands.
        let screen = origin?.screen
        // The countdown holds while the copy runs, so nothing files the Shot twice.
        isCopying = true
        pauseClock()
        Task {
            do {
                try await store.copy(shot)
            } catch {
                report(error, doing: "copy Shot \(shot.uuidString)")
                stage.showCopyNotice(CopyTarget.image.notice(didCopy: false), on: screen)
                isCopying = false
                guard self.shot == shot, !self.isLeaving else { return }
                // The copy failed, so the card stays the Shot's and its countdown runs on.
                lastTick = .now
                startTimer()
                return
            }
            stage.showCopyNotice(CopyTarget.image.notice(didCopy: true), on: screen)
            isCopying = false
            guard self.shot == shot else { return }
            fileNow()
        }
    }

    /// The card's `✕`: the one thing that loses a Shot.
    func discard() {
        guard let shot, !isLeaving else { return }
        do {
            try store.discardPendingShot()
        } catch {
            report(error, doing: "discard Shot \(shot.uuidString)")
        }
        flyAway()
    }

    /// A click on the image, or on the card's Comment button: the countdown stops for good and
    /// the editor takes the Shot over, flying the card and its Shot from where they rest into the
    /// sheet. The Comment button opens it with the Comment taking the keys. The Shot stays pending
    /// until the editor files it.
    func openEditor(focusingComment: Bool = false) {
        guard let shot, !isLeaving, let origin else { return }
        let handover = EditorHandover(
            screen: origin.screen,
            card: Self.stageFrame(Self.frame(on: origin.screen), on: origin.screen),
            shot: Self.stageFrame(Self.shotFrame(on: origin.screen), on: origin.screen)
        )
        handOver()
        onOpenEditor?(shot, handover, focusingComment)
    }

    /// The card dragged into another app: the file `copyFiles` wrote for the Shot.
    ///
    /// The Shot is filed when the app it is dropped on reads the file, so a drag that
    /// goes nowhere leaves the card and its countdown alone. Both `public.png` and
    /// `public.file-url` are offered, the pair a Copy puts on the pasteboard.
    func dragOut() -> NSItemProvider? {
        guard let shot, let dragFile else { return nil }
        let provider = NSItemProvider()
        provider.suggestedName = dragFile.deletingPathExtension().lastPathComponent
        for type in [UTType.png, UTType.fileURL] {
            provider.registerFileRepresentation(
                forTypeIdentifier: type.identifier,
                fileOptions: [],
                visibility: .all
            ) { completion in
                Task { @MainActor in self.dropped(shot) }
                completion(dragFile, false, nil)
                return nil
            }
        }
        return provider
    }

    /// A drop took the file: the Shot is filed, which is also what takes the card away.
    private func dropped(_ shot: Shot.ID) {
        guard self.shot == shot else { return }
        fileNow()
    }

    // MARK: - Ending

    /// Another surface took the stage — the welcome card's Done flight, or the palette:
    /// the card goes at once and the Shot it shows is filed, as a capture replacing the
    /// card files it. No flight, because the stage is already drawing something else, and
    /// no countdown left running to empty that surface later (issue #25).
    private func evicted() {
        fileAtOnce()
    }

    /// Empties the card at once and stops its clock and keys, cancelling whatever flight
    /// was running. What the Store holds is the caller's business: filing, copying,
    /// discarding, or leaving it pending.
    private func dismiss() {
        reset()
        stage.clear(owner)
    }

    /// Hands the Shot to the editor: the card stops everything it was doing, and the stage
    /// keeps drawing the card until the editor's content replaces it in the same turn, so
    /// the flight into the sheet starts on the card itself.
    private func handOver() {
        reset()
        // The editor draws in this same turn: the stage changes hands without being emptied,
        // and the card is not told it was replaced by the surface it just handed over to.
        stage.release(owner)
    }

    /// Puts the card back to nothing shown, with no flight on its way and no keys or mouse
    /// held.
    private func reset() {
        // A flight still on its way must not land on the card that follows it.
        flight += 1
        stopClock()
        isCopying = false
        shot = nil
        origin = nil
        image = nil
        dragFile = nil
        phase = .resting
        morph = 1
        glassOpacity = 1
        shotOpacity = 1
        panesOpacity = 1
    }

    /// Reported the way CaptureSession reports: the Preview must never take focus, so
    /// nothing it can show an alert on.
    private func report(_ error: any Error, doing action: String) {
        FileHandle.standardError.write(Data("Slots could not \(action): \(error)\n".utf8))
    }
}
