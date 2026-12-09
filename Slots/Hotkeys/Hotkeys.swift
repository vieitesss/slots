import AppKit
import Carbon.HIToolbox
import Observation

/// Registers the two Hotkeys with Carbon and reports what became of each binding.
@MainActor
@Observable
final class Hotkeys {
    /// What became of a binding's registration.
    enum State: Equatable {
        case registered
        /// Another app holds it. The binding stays saved and is retried on the next launch.
        case inUseByAnotherApp
        /// Open palette is cleared, so nothing is registered and no banner shows.
        case cleared
        /// Slots won't register it; the reason is what the recorder shows.
        case refused(String)
    }

    /// The one set of registrations in the app: the recorder in Settings rebinds what
    /// the Hotkeys fire on, so it has to be the same instance.
    static let shared = Hotkeys()

    let settings: HotkeySettings
    private(set) var capture: State = .cleared
    private(set) var openPalette: State = .cleared

    /// Runs when a Hotkey fires; set both before `start()`.
    var onCapture: (() -> Void)?
    var onOpenPalette: (() -> Void)?

    @ObservationIgnored private var registrations: [HotkeyAction: EventHotKeyRef] = [:]
    @ObservationIgnored private var handler: EventHandlerRef?
    /// How many holders have the Hotkeys standing down, so the recorder and an open menu can
    /// each hold them off without releasing the other's hold.
    @ObservationIgnored private var suspensions = 0

    /// `'Slts'`, the four-character code Carbon tags Slots's Hotkeys with.
    @ObservationIgnored private static let signature = OSType(0x536C_7473)

    init(settings: HotkeySettings = HotkeySettings()) {
        self.settings = settings
    }

    func state(for action: HotkeyAction) -> State {
        switch action {
        case .capture: capture
        case .openPalette: openPalette
        }
    }

    /// Registers both saved bindings and installs the one event handler that serves them.
    func start() {
        installHandler()
        register(.capture)
        register(.openPalette)
    }

    /// Stops both Hotkeys listening while the recorder waits for a key press, or while a menu of
    /// Slots's own tracks the mouse.
    ///
    /// A registered Hotkey is handled before the window sees the key, so a press of the
    /// current binding would capture instead of becoming the new one, and an open menu never sees
    /// it at all: Carbon queues the press until the app's own event loop runs again, which menu
    /// tracking holds off. The states stay as they were, so no row changes under the user.
    func suspend() {
        suspensions += 1
        guard suspensions == 1 else { return }
        unregister(.capture)
        unregister(.openPalette)
    }

    /// Puts both Hotkeys back on their saved bindings and re-reads what became of each.
    func resume() {
        guard suspensions > 0 else { return }
        suspensions -= 1
        guard suspensions == 0 else { return }
        register(.capture)
        register(.openPalette)
    }

    /// Rebinds at runtime: the old binding goes, the new one is registered, the state follows.
    ///
    /// Returns the refusal reason and saves nothing when Slots won't register the shortcut,
    /// including when the other Hotkey already holds it: the old binding stays registered
    /// and saved.
    @discardableResult
    func rebind(_ action: HotkeyAction, to hotkey: Hotkey) -> String? {
        if let refusal = hotkey.refusal { return refusal }
        if let refusal = duplicate(hotkey, for: action) { return refusal }
        unregister(action)
        switch action {
        case .capture: settings.setCapture(hotkey)
        case .openPalette: settings.setOpenPalette(hotkey)
        }
        // A recorder holding the Hotkeys off registers the new binding when it resumes,
        // so nothing fires between the key press and the end of the recording.
        if suspensions == 0 { register(action) }
        return nil
    }

    /// Unregisters Open palette and forgets its binding; no banner follows.
    func clearOpenPalette() {
        unregister(.openPalette)
        settings.setOpenPalette(nil)
        openPalette = .cleared
    }

    private func register(_ action: HotkeyAction) {
        guard let hotkey = settings.hotkey(for: action) else {
            set(.cleared, for: action)
            return
        }
        if let refusal = hotkey.refusal {
            set(.refused(refusal), for: action)
            return
        }
        // A duplicate saved by hand: Capture keeps the shortcut and Open palette is refused.
        if action == .openPalette, let refusal = duplicate(hotkey, for: action) {
            set(.refused(refusal), for: action)
            return
        }
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            hotkey.keyCode,
            UInt32(hotkey.modifiers.rawValue),
            EventHotKeyID(signature: Self.signature, id: action.rawValue),
            GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive),
            &reference
        )
        guard status == noErr, let reference else {
            set(.inUseByAnotherApp, for: action)
            return
        }
        registrations[action] = reference
        set(.registered, for: action)
    }

    private func unregister(_ action: HotkeyAction) {
        guard let reference = registrations.removeValue(forKey: action) else { return }
        UnregisterEventHotKey(reference)
    }

    /// The reason `hotkey` can't go to `action` because the other Hotkey holds it.
    private func duplicate(_ hotkey: Hotkey, for action: HotkeyAction) -> String? {
        let other: HotkeyAction = action == .capture ? .openPalette : .capture
        guard settings.hotkey(for: other) == hotkey else { return nil }
        return "Already used by \(other.name)."
    }

    private func set(_ state: State, for action: HotkeyAction) {
        switch action {
        case .capture: capture = state
        case .openPalette: openPalette = state
        }
    }

    private func installHandler() {
        guard handler == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            hotkeyEventHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &handler
        )
    }

    /// Runs the action a Hotkey id stands for; false when the id is not one of ours.
    fileprivate func handle(_ id: EventHotKeyID) -> Bool {
        guard id.signature == Self.signature,
              let action = HotkeyAction(rawValue: id.id)
        else { return false }
        switch action {
        case .capture: onCapture?()
        case .openPalette: onOpenPalette?()
        }
        return true
    }
}

/// Carbon calls this on the main thread, which `assumeIsolated` states to the compiler.
private let hotkeyEventHandler: EventHandlerUPP = { _, event, userData in
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var id = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &id
    )
    guard status == noErr else { return status }
    let hotkeys = Unmanaged<Hotkeys>.fromOpaque(userData).takeUnretainedValue()
    return MainActor.assumeIsolated {
        hotkeys.handle(id) ? noErr : OSStatus(eventNotHandledErr)
    }
}
