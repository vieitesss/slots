import AppKit
import Observation
import SlotsKit
import SwiftUI
import UniformTypeIdentifiers

struct PreviewOrigin {
    let screen: NSScreen
    let rect: NSRect
}

@MainActor
@Observable
final class Preview {
    static let size = PreviewCard.size
    static let margin = PreviewCard.margin
    static let countdown: TimeInterval = 5
    static let tick: TimeInterval = 1 / 30
    private static let thumbnailPixels = 1000

    enum Phase: Equatable {
        case arriving
        case resting
        case filing
        case discarding
    }

    private(set) var shot: Shot.ID?
    private(set) var origin: PreviewOrigin?
    private(set) var image: CGImage?
    private(set) var qr: [String] = []
    private(set) var progress = 1.0
    private(set) var isHovering = false

    private(set) var phase = Phase.resting
    private(set) var morph: CGFloat = 1
    private(set) var glassOpacity: CGFloat = 1
    private(set) var shotOpacity: CGFloat = 1
    private(set) var panesOpacity: CGFloat = 1

    var iconFrame: (() -> NSRect?)?
    var onFiling: (() -> Void)?

    var onOpenEditor: ((Shot.ID, EditorHandover, Bool) -> Void)?

    var currentSlot: Int { store.library.currentSlot }

    private let store: Store
    private let stage: Stage
    private let owner = Stage.Owner()
    private let hotkeys = PreviewHotkeys()
    private var timer: Timer?
    private var reading: Task<Void, Never>?
    private var isCopying = false
    private var remaining = Preview.countdown
    private var lastTick = Date.now
    private var flight = 0
    private var dragFile: URL?

    init(store: Store, stage: Stage) {
        self.store = store
        self.stage = stage
        hotkeys.onFile = { [weak self] in self?.fileNow() }
        hotkeys.onCopy = { [weak self] in self?.copyAndFile() }
        hotkeys.onSlot = { [weak self] slot in self?.file(into: slot) }
        owner.onEvicted = { [weak self] in self?.evicted() }
    }

    static func frame(on screen: NSScreen) -> NSRect {
        let visible = screen.visibleFrame
        return NSRect(
            x: visible.maxX - margin - size.width,
            y: visible.maxY - margin - size.height,
            width: size.width,
            height: size.height
        )
    }

    private static func shotFrame(on screen: NSScreen) -> NSRect {
        let card = frame(on: screen)
        let padding = PreviewCard.padding
        return NSRect(
            x: card.minX + padding,
            y: card.minY + padding,
            width: PreviewCard.imageSize.width,
            height: PreviewCard.imageSize.height
        )
    }

    private static func stageFrame(_ rect: NSRect, on screen: NSScreen) -> CGRect {
        CGRect(
            x: rect.minX - screen.frame.minX,
            y: screen.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    func show(_ shot: Shot.ID, from origin: PreviewOrigin) {
        dismiss()
        self.shot = shot
        self.origin = origin
        remaining = Self.countdown
        lastTick = .now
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
        readQRCodes(in: shot)
        startTimer()
    }

    /// Reads the QR codes in the Shot's own image, not the thumbnail, off the main thread.
    private func readQRCodes(in shot: Shot.ID) {
        reading?.cancel()
        qr = []
        reading = Task {
            let payloads: [String]
            do {
                let image = try await store.originalImage(for: shot)
                payloads = await Task.detached(priority: .userInitiated) {
                    QRReader.payloads(in: image)
                }.value
            } catch {
                report(error, doing: "read the QR codes in the captured Shot")
                return
            }
            guard !Task.isCancelled, self.shot == shot else { return }
            qr = payloads
        }
    }

    /// The QR code's link opens in the browser; its text goes to the pasteboard. Unlike Copy, it
    /// leaves the Shot where it is and lets the countdown run.
    func useQR(_ payload: String) {
        if let url = QRReader.url(for: payload) {
            NSWorkspace.shared.open(url)
            return
        }
        store.copyText(payload)
        stage.showCopyNotice(CopyTarget.qr.notice(didCopy: true), on: origin?.screen)
    }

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

    private func arrive() {
        let flight = beginFlight(.arriving)
        Task { @MainActor in
            guard flight == self.flight else { return }
            withAnimation(.easeOut(duration: 0.12)) { self.glassOpacity = 1 }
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

    private enum Landing {
        case resting
        case gone
    }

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

    private func landed(_ flight: Int, in landing: Landing) {
        guard flight == self.flight else { return }
        switch landing {
        case .resting:
            phase = .resting
        case .gone:
            dismiss()
        }
    }

    private func startTimer() {
        pauseClock()
        let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // Common modes, so the countdown keeps moving while a drag tracks the pointer.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard cardDisplayExists else {
            fileNow()
            return
        }
        pollPointer()
        let now = Date.now
        let elapsed = now.timeIntervalSince(lastTick)
        lastTick = now
        guard !isHovering else { return }
        remaining -= elapsed
        progress = max(0, remaining / Self.countdown)
        if remaining <= 0 {
            fileNow()
        }
    }

    private var cardDisplayExists: Bool {
        guard let screen = origin?.screen else { return true }
        return NSScreen.screens.contains { $0.displayID == screen.displayID }
    }

    func pollPointer() {
        guard phase == .resting, let origin else { return }
        let hovering = Self.frame(on: origin.screen).contains(NSEvent.mouseLocation)
        guard hovering != isHovering else { return }
        if hovering {
            isHovering = true
            stage.takeMouse(true, on: origin.screen, owner: owner)
            hotkeys.register()
        } else {
            isHovering = false
            stage.takeMouse(false, on: origin.screen, owner: owner)
            hotkeys.unregister()
        }
    }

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
        remaining = Self.countdown
        progress = 1
    }

    private func pauseClock() {
        timer?.invalidate()
        timer = nil
    }

    private var isLeaving: Bool { phase == .filing || phase == .discarding }

    func fileNow() {
        file(into: nil)
    }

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

    func copyAndFile() {
        guard let shot, !isCopying, !isLeaving else { return }
        let screen = origin?.screen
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

    func discard() {
        guard let shot, !isLeaving else { return }
        do {
            try store.discardPendingShot()
        } catch {
            report(error, doing: "discard Shot \(shot.uuidString)")
        }
        flyAway()
    }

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

    private func dropped(_ shot: Shot.ID) {
        guard self.shot == shot else { return }
        fileNow()
    }

    /// Another surface took the stage — the welcome card's Done flight, or the palette:
    /// the card goes at once and the Shot it shows is filed, as a capture replacing the
    /// card files it. No flight, because the stage is already drawing something else, and
    /// no countdown left running to empty that surface later (issue #25).
    private func evicted() {
        fileAtOnce()
    }

    private func dismiss() {
        reset()
        stage.clear(owner)
    }

    private func handOver() {
        reset()
        stage.release(owner)
    }

    private func reset() {
        flight += 1
        stopClock()
        reading?.cancel()
        reading = nil
        qr = []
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

    private func report(_ error: any Error, doing action: String) {
        FileHandle.standardError.write(Data("Slots could not \(action): \(error)\n".utf8))
    }
}
