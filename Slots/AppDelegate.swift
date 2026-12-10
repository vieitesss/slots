import AppKit
import SlotsKit

/// Owns the `Store` and the Menu bar icon. The SwiftUI `App` only declares scenes.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// One stage panel per screen for every transient surface (ADR 0006).
    private let stage = Stage()
    private var store: Store?
    private var captureSession: CaptureSession?
    private var preview: Preview?
    private var editor: Editor?
    private var palette: Palette?
    private var statusItem: NSStatusItem?
    /// Whether the tray glyph has the Menu bar icon while a filed Shot settles.
    private var isShowingTray = false
    /// The pending end of the tray glyph, cancelled when a new file replaces it.
    private var trayGlyph: Task<Void, Never>?
    private var hotkeys: Hotkeys?
    /// The pending click, while it awaits the permission read that builds the menu.
    private var clickTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let store: Store
        do {
            store = try Store(root: Self.launchRoot)
        } catch {
            presentLibraryFailure(error)
            return
        }
        self.store = store
        captureSession = CaptureSession(store: store, stage: stage)
        let preview = Preview(store: store, stage: stage)
        // A filed Shot flies into the Menu bar icon, which is the status item.
        preview.iconFrame = { [weak self] in self?.iconFrame }
        // Done collapses the welcome card into the same icon, on the same Stage, and the
        // icon holds its tray glyph while the card lands.
        WelcomeWindow.iconFrame = { [weak self] in self?.iconFrame }
        WelcomeWindow.stage = stage
        WelcomeWindow.onFiling = { [weak self] in self?.showTrayGlyph() }
        preview.onFiling = { [weak self] in self?.showTrayGlyph() }
        // A click on the Preview's image or its Comment button hands the Shot to the editor,
        // starting from where the card and its Shot are.
        preview.onOpenEditor = { [weak self] shot, handover, focusingComment in
            self?.openEditor(shot, from: handover, focusingComment: focusingComment)
        }
        // A capture ends at the Preview, which files or discards what it shows.
        captureSession?.onCaptured = { [weak preview] shot, origin in
            preview?.show(shot, from: origin)
        }
        self.preview = preview

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(statusButtonClicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        trackCurrentSlot()

        let hotkeys = Hotkeys.shared
        hotkeys.onCapture = { [weak self] in self?.hotkeyCapture() }
        hotkeys.onOpenPalette = { [weak self] in self?.hotkeyOpenPalette() }
        hotkeys.start()
        self.hotkeys = hotkeys
        palette = Palette(store: store, stage: stage, hotkeys: hotkeys)
        // `↩` in the palette opens the Shot in the editor, which flies in from the large view.
        palette?.onOpenEditor = { [weak self] shot, handover in
            self?.openEditor(shot, from: handover)
        }
        // A click on the icon is Slots' own: the palette reads the icon's rect so that click
        // toggles it rather than counting as an outside click that closes it.
        palette?.menuBarIconFrame = { [weak self] in self?.iconButtonFrame }

        // Permissions only move on a read, so the moments they can have moved are the
        // moments Slots reads again. No timer: another app coming to the front covers a
        // grant made in System Settings, and the dot follows it.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in await Permissions.shared.refresh() }
        }

        // A launch without the welcome flag shows the card, which is also what a "Quit &
        // Reopen" during setup runs into. Deferred one turn so the SwiftUI scenes have
        // their openers.
        Task { @MainActor in
            guard !WelcomeState.isFinished else { return }
            WelcomeWindow.open()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store else { return .terminateNow }
        Task { [editor, palette] in
            // An open editor holds the last typed Comment in its own pending write, and a
            // Re-capture's old image until its session ends: both land before the quit's own
            // write (spec 24, story 150). An open palette holds its Comment the same way.
            await editor?.finishForQuit()
            palette?.finishForQuit()
            do {
                try await store.flushForQuit()
            } catch {
                // A failed write must not trap the app open: report it and quit.
                FileHandle.standardError.write(Data("Slots could not write on quit: \(error)\n".utf8))
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Slots lives in the menu bar, so no window closing is a reason to quit. SwiftUI
    /// answers `true` by default, and every transient surface is a panel: closing the
    /// last one, the Capture overlay or the grant bar, asked to terminate the app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// The Menu bar icon shows the Slots mark and the Current Slot's number, with an
    /// orange dot while Screen Recording is missing. Both values are read here, before
    /// the tray glyph has any say, so a grant that comes or goes redraws the icon in every
    /// case.
    private func trackCurrentSlot() {
        guard let store else { return }
        withObservationTracking {
            let slot = store.library.currentSlot
            let needsAttention = !Permissions.shared.screenRecording
            showCurrentSlot(slot, needsAttention: needsAttention)
        } onChange: { [weak self] in
            // Fires before the write lands; re-reading on the next main-actor turn sees it.
            Task { @MainActor in self?.trackCurrentSlot() }
        }
    }

    private func showCurrentSlot(_ slot: Int, needsAttention: Bool) {
        // The tray glyph holds the icon while a filed Shot settles into it, and comes back
        // here when it ends.
        guard !isShowingTray else { return }
        statusItem?.button?.image = MenuBarIcon.slot(slot, needsAttention: needsAttention)
    }

    /// The Menu bar icon's frame in screen space, which is where a filed Shot flies.
    private var iconFrame: NSRect? {
        statusItem?.button?.window?.frame
    }

    /// The Menu bar icon's own rect in screen space, which is the part a click lands on: the
    /// button's bounds are the icon, wherever the status bar draws it.
    private var iconButtonFrame: NSRect? {
        guard let button = statusItem?.button else { return nil }
        return button.window.map { $0.convertToScreen(button.convert(button.bounds, to: nil)) }
    }

    /// Shows a tray glyph while a filed Shot lands, then puts the Current Slot back, so
    /// the Shot visibly goes somewhere.
    private func showTrayGlyph() {
        // A second file restarts the 0.6 s: the glyph stays up from the latest one.
        trayGlyph?.cancel()
        isShowingTray = true
        statusItem?.button?.image = MenuBarIcon.tray(
            needsAttention: !Permissions.shared.screenRecording
        )
        trayGlyph = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            isShowingTray = false
            // A plain redraw: the tracking already live from `trackCurrentSlot` read both
            // values, so a grant that moved during the 600 ms is drawn and stays observed.
            if let slot = store?.library.currentSlot {
                showCurrentSlot(slot, needsAttention: !Permissions.shared.screenRecording)
            }
        }
    }

    @objc private func statusButtonClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else { return }
        // The button that was clicked decides, and `⌃` only adds to it: AppKit rewrites a
        // `⌃`-click as a right-mouse click whose flags arrive with no `⌃` left in them, so
        // reading the modifiers alone sends that click to the palette (spec 24, Menu bar icon).
        let button: MenuBarClick.Button
        switch event.type {
        case .rightMouseDown, .rightMouseUp, .rightMouseDragged: button = .right
        default: button = .left
        }
        let click = MenuBarClick(
            button: button,
            controlHeld: event.modifierFlags.contains(.control)
        )
        // One click is pending at a time: a second one while the menu's read is in flight is
        // dropped, so two menus can never queue one behind the other.
        guard clickTask == nil else { return }
        // A click is one of the moments Slots reads the permissions again, so the dot follows a
        // grant the user just made. The menu waits for that read, so it never offers to allow a
        // permission that is already on; the palette does not depend on it, so its click acts
        // now and the dot follows in its own time.
        guard click == .menu else {
            Task { await Permissions.shared.refresh() }
            // The palette opens on the screen whose menu bar was clicked: the pointer is on it.
            palette?.toggle(on: screen(containing: NSEvent.mouseLocation))
            return
        }
        clickTask = Task {
            await Permissions.shared.refresh()
            // The menu tracks the mouse in a run loop of its own until it closes, so it is
            // shown from the run loop rather than from the Task: a job parked inside the
            // tracking holds the main actor, and the quit that answers from a job of its own
            // (spec 24, story 150) would wait for it forever.
            RunLoop.main.perform {
                MainActor.assumeIsolated {
                    defer { self.clickTask = nil }
                    let menu = self.makeMenu()
                    // The Hotkeys stand down while the menu tracks: Carbon queues a press of one
                    // until the app's own event loop runs again, so a registered Capture would
                    // wait for the menu to close. Standing down lets the press reach the menu,
                    // whose Capture and Open Slots items carry it as their key equivalent.
                    self.hotkeys?.suspend()
                    defer { self.hotkeys?.resume() }
                    // Handing the menu to the status item is how AppKit drops a status menu: it
                    // hangs under the icon with every item shown, where `popUp` at a point above
                    // the icon was scrolled to hide the first items behind an arrow.
                    self.statusItem?.menu = menu
                    self.statusItem?.button?.performClick(nil)
                    self.statusItem?.menu = nil
                }
            }
        }
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        // Without Screen Recording every capture would fail, so the way to grant it sits
        // above Capture, which is the one thing the grant is for.
        if !Permissions.shared.screenRecording {
            let allow = NSMenuItem(
                title: "Allow Screen Recording…",
                action: #selector(allowScreenRecording(_:)),
                keyEquivalent: ""
            )
            allow.target = self
            menu.addItem(allow)
            menu.addItem(.separator())
        }

        // The right-click Capture item is the fallback while the Capture Hotkey is
        // in use by another app, and the open menu's way back to the Hotkey's own action: the
        // Hotkeys stand down while the menu tracks, so each item carries its binding as the key
        // equivalent the menu answers to.
        let capture = NSMenuItem(
            title: "Capture",
            action: #selector(startCapture(_:)),
            keyEquivalent: ""
        )
        capture.target = self
        if let hotkey = hotkeys?.settings.capture { capture.carry(hotkey) }
        menu.addItem(capture)
        let openSlots = NSMenuItem(
            title: "Open Slots",
            action: #selector(openSlots(_:)),
            keyEquivalent: ""
        )
        openSlots.target = self
        if let hotkey = hotkeys?.settings.openPalette { openSlots.carry(hotkey) }
        menu.addItem(openSlots)

        menu.addItem(.separator())
        let settings = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings(_:)),
            keyEquivalent: ","
        )
        settings.target = self
        menu.addItem(settings)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Slots", action: #selector(quit(_:)), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        return menu
    }

    @objc private func startCapture(_ sender: Any?) {
        // A Hotkey or the Capture item pressed while the editor is open acts as Done first,
        // so switching tasks never loses an edit (spec 24, story 45).
        finishEditor()
        // A capture replaces the Preview: the Shot it shows is filed at once, with no
        // flight, so the capture starts over an empty stage and never loses a Shot.
        preview?.fileAtOnce()
        captureSession?.start()
    }

    /// The way to fix a missing Screen Recording grant from the menu bar: the same drag
    /// flow every other Allow… starts.
    @objc private func allowScreenRecording(_ sender: Any?) {
        GrantFlow.start(.screenRecording)
    }

    /// The Capture Hotkey takes the Menu item's path, so a press during a capture
    /// cancels it.
    func hotkeyCapture() {
        startCapture(nil)
    }

    func hotkeyOpenPalette() {
        // A press while the editor is open acts as Done first, as the Capture Hotkey does
        // (spec 24, story 45).
        finishEditor()
        // A running capture ends the way Esc would: a permission reading still in flight is
        // dropped instead of drawing over what follows (issue #25).
        captureSession?.cancel()
        // The palette goes where the pointer is, and it takes the stage: anything the two above
        // left mid-flight is evicted rather than drawn over (spec 24, story 84).
        palette?.toggle(on: screen(containing: NSEvent.mouseLocation))
    }

    /// Opens the editor for one Shot, with its Comment taking the keys when `focusingComment`.
    /// The editor owns itself until it ends.
    private func openEditor(
        _ shot: Shot.ID,
        from handover: EditorHandover,
        focusingComment: Bool = false
    ) {
        guard let store else { return }
        let editor = Editor(store: store, stage: stage, shot: shot, handover: handover)
        editor.isCommentFocused = focusingComment
        editor.iconFrame = { [weak self] in self?.iconFrame }
        editor.onFiling = { [weak self] in self?.showTrayGlyph() }
        editor.onEnd = { [weak self] in self?.editor = nil }
        // Re-capture runs the Capture session's own flow and hands the image back to the editor.
        editor.captureAgain = { [weak self] result in
            self?.captureSession?.startRecapture(result)
        }
        self.editor = editor
        editor.open()
    }

    /// Done without a flight, for a Hotkey that needs the stage: the editor's Shot is filed now,
    /// so what follows starts over an empty stage.
    private func finishEditor() {
        editor?.finishAtOnce()
    }

    @objc private func openSettings(_ sender: Any?) {
        SettingsWindow.open?()
    }

    /// The menu bar menu's Open Slots: the palette, where the pointer is.
    @objc private func openSlots(_ sender: Any?) {
        palette?.open(on: screen(containing: NSEvent.mouseLocation))
    }

    /// The screen a point is on, which is the one a surface opens on: the pointer's, or the menu
    /// bar the pointer clicked. `PaletteLayout` owns the rule, so a point in a gap between
    /// displays opens on the nearest screen (spec 24, story 84).
    private func screen(containing point: CGPoint) -> NSScreen? {
        let screens = NSScreen.screens
        guard let index = PaletteLayout.screenIndex(containing: point, screens: screens.map(\.frame))
        else { return nil }
        return screens[index]
    }

    @objc private func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    /// The library folder a launch names with `-SlotsRoot <path>`, so a test run keeps its
    /// Shots and Copies out of the user's own library. Read from the launch arguments only,
    /// never from saved defaults; without the argument, the default Application Support one.
    private static var launchRoot: URL? {
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        guard let path = arguments["SlotsRoot"] as? String else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    /// A refused `library.json` stops launch instead of being overwritten.
    /// The alert's window is ordered front first: activation requested while
    /// Slots owns no window is refused, and `runModal` would then show the
    /// alert behind whatever app was frontmost.
    private func presentLibraryFailure(_ error: any Error) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Slots can't open your library."
        alert.informativeText = """
            \(error.localizedDescription)

            Slots left the file untouched and will quit.
            """
        alert.addButton(withTitle: "Quit")
        alert.window.makeKeyAndOrderFront(nil)
        Activation.activate()
        alert.runModal()
        NSApp.terminate(nil)
    }
}

private extension NSMenuItem {
    /// Carries a Hotkey as this item's key equivalent, so an open menu answers to the same press
    /// the Hotkey does: AppKit matches a character with a modifier mask, where a Hotkey holds
    /// Carbon's virtual key code and Carbon's masks.
    func carry(_ hotkey: Hotkey) {
        switch hotkey.key {
        case .character(let character):
            keyEquivalent = character
        case .function(let number):
            // AppKit names F1 through F20 by the unichar of F1 and the key's distance from it.
            let scalar = UnicodeScalar(UInt16(NSF1FunctionKey) + UInt16(clamping: number - 1))
            keyEquivalent = scalar.map(String.init) ?? ""
        }
        var modifiers: NSEvent.ModifierFlags = []
        if hotkey.modifiers.contains(.command) { modifiers.insert(.command) }
        if hotkey.modifiers.contains(.shift) { modifiers.insert(.shift) }
        if hotkey.modifiers.contains(.option) { modifiers.insert(.option) }
        if hotkey.modifiers.contains(.control) { modifiers.insert(.control) }
        keyEquivalentModifierMask = modifiers
    }
}
