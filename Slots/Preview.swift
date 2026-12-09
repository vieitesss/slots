import AppKit
import Observation
import SlotsKit
import SwiftUI
import UniformTypeIdentifiers

/// Where a Shot came from: the screen it was captured on and the rect it covered, in
/// AppKit's screen space. A later item flies the Shot from here into the card.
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

    /// The Shot the card shows, while it shows one.
    private(set) var shot: Shot.ID?
    /// The screen and rect the Shot came from, for the flight a later item adds.
    private(set) var origin: PreviewOrigin?
    private(set) var image: CGImage?
    /// What is left of the countdown, from 1 down to 0.
    private(set) var progress = 1.0
    private(set) var isHovering = false

    /// Runs when the Shot's image is clicked: the editor lands here with app-editor.
    /// Until then a click only stops the countdown.
    var onOpenEditor: ((Shot.ID) -> Void)?

    /// The Slot a file-now goes to, and the one the card's Slot strip marks.
    var currentSlot: Int { store.library.currentSlot }

    private let store: Store
    private let stage: Stage
    private let hotkeys = PreviewHotkeys()
    private var timer: Timer?
    /// Whether a copy is on its way: a second Copy waits for the first one, because
    /// two copies of the same Shot cannot both be the one that files it.
    private var isCopying = false
    private var remaining = Preview.duration
    private var lastTick = Date.now
    /// The file a drag-out hands to another app. Written with the card, because a drag
    /// has to produce its file the moment it starts.
    private var dragFile: URL?

    init(store: Store, stage: Stage) {
        self.store = store
        self.stage = stage
        hotkeys.onFile = { [weak self] in self?.fileNow() }
        hotkeys.onCopy = { [weak self] in self?.copyAndFile() }
        hotkeys.onSlot = { [weak self] slot in self?.file(into: slot) }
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
        stage.present(on: origin.screen) { [weak self] screen in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(PreviewCard(preview: self, screen: screen))
        }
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
        guard let origin else { return }
        let hovering = Self.frame(on: origin.screen).contains(NSEvent.mouseLocation)
        guard hovering != isHovering else { return }
        if hovering {
            isHovering = true
            stage.takeMouse(true, on: origin.screen)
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
        stage.takeMouse(false, on: origin?.screen)
        hotkeys.unregister()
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

    /// Hover + `⌘S`, and the end of the countdown: the Shot goes into the Current Slot.
    func fileNow() {
        file(into: nil)
    }

    /// Hover + `1`-`5`, the card's Slot strip, and file-now. The Slot becomes current.
    func file(into slot: Int?) {
        guard let shot else { return }
        dismiss()
        do {
            if let slot {
                try store.filePendingShot(into: slot)
            } else {
                try store.filePendingShot()
            }
        } catch {
            report(error, doing: "file Shot \(shot.uuidString)")
        }
    }

    /// Hover + `⌘C`, and the card's Copy button: copied so it can be pasted at once,
    /// and filed so it is still kept.
    func copyAndFile() {
        guard let shot, !isCopying else { return }
        // The countdown holds while the copy runs, so nothing files the Shot twice.
        isCopying = true
        pauseClock()
        Task {
            do {
                try await store.copy(shot)
            } catch {
                report(error, doing: "copy Shot \(shot.uuidString)")
                isCopying = false
                guard self.shot == shot else { return }
                // The copy failed, so the card stays the Shot's and its countdown runs on.
                lastTick = .now
                startTimer()
                return
            }
            isCopying = false
            guard self.shot == shot else { return }
            fileNow()
        }
    }

    /// The card's `✕`: the one thing that loses a Shot.
    func discard() {
        guard let shot else { return }
        dismiss()
        do {
            try store.discardPendingShot()
        } catch {
            report(error, doing: "discard Shot \(shot.uuidString)")
        }
    }

    /// A click on the image: the countdown stops for good and the editor opens. The
    /// Shot stays pending until the editor files it.
    func openEditor() {
        guard let shot else { return }
        dismiss()
        onOpenEditor?(shot)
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

    /// Empties the card and stops its clock and keys. What the Store holds is the
    /// caller's business: filing, copying, discarding, or leaving it pending.
    private func dismiss() {
        stopClock()
        isCopying = false
        shot = nil
        origin = nil
        image = nil
        dragFile = nil
        stage.clear()
    }

    /// Reported the way CaptureSession reports: the Preview must never take focus, so
    /// nothing it can show an alert on.
    private func report(_ error: any Error, doing action: String) {
        FileHandle.standardError.write(Data("Slots could not \(action): \(error)\n".utf8))
    }
}
