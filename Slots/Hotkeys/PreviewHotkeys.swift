import AppKit
import Carbon.HIToolbox

/// The keys the Preview answers to while the pointer is over its card: `⌘S`, `⌘C`,
/// and `1` through `5`.
///
/// They are Carbon Hot keys, the same mechanism the Capture and Open palette Hotkeys
/// use, and for the same reason: Carbon delivers them whatever app is frontmost, so the
/// Preview never asks Slots to activate or to take keyboard focus (ADR 0006). Each one
/// lives only while the pointer is over the card, so the app underneath keeps its own
/// `⌘S` and its `1`-`5` everywhere else.
@MainActor
final class PreviewHotkeys {
    /// `⌘S`: file the Shot into the Current Slot now.
    var onFile: (() -> Void)?
    /// `⌘C`: copy the Shot and file it.
    var onCopy: (() -> Void)?
    /// `1`-`5`: file the Shot into that Slot and make it current.
    var onSlot: ((Int) -> Void)?

    private var registrations: [UInt32: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?

    /// `'Sltp'`, a four-character code of its own: a press meant for the Hotkeys or
    /// for another app's registration never lands here.
    private static let signature = OSType(0x536C_7470)

    private struct Binding {
        let id: UInt32
        let keyCode: UInt32
        let modifiers: UInt32
    }

    /// The ids Carbon hands back, one per key.
    private enum Action: UInt32 {
        case file = 1
        case copy = 2
        /// Slots 1 through 5 are this plus the Slot's number.
        case slot = 10
    }

    /// `kVK_ANSI_1` through `kVK_ANSI_5`.
    private static let digitKeyCodes: [UInt32] = [
        UInt32(kVK_ANSI_1),
        UInt32(kVK_ANSI_2),
        UInt32(kVK_ANSI_3),
        UInt32(kVK_ANSI_4),
        UInt32(kVK_ANSI_5)
    ]

    private static var bindings: [Binding] {
        let command = UInt32(Hotkey.Modifiers.command.rawValue)
        var bindings = [
            Binding(id: Action.file.rawValue, keyCode: UInt32(kVK_ANSI_S), modifiers: command),
            Binding(id: Action.copy.rawValue, keyCode: UInt32(kVK_ANSI_C), modifiers: command)
        ]
        for (index, keyCode) in digitKeyCodes.enumerated() {
            bindings.append(Binding(id: Action.slot.rawValue + UInt32(index + 1), keyCode: keyCode, modifiers: 0))
        }
        return bindings
    }

    /// Registers every key the card answers to. A key another app, or one of the
    /// Hotkeys, already holds is left to it: the card still answers to the rest.
    func register() {
        guard registrations.isEmpty else { return }
        installHandler()
        for binding in Self.bindings {
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(
                binding.keyCode,
                binding.modifiers,
                EventHotKeyID(signature: Self.signature, id: binding.id),
                GetApplicationEventTarget(),
                OptionBits(kEventHotKeyExclusive),
                &reference
            )
            guard status == noErr, let reference else { continue }
            registrations[binding.id] = reference
        }
    }

    /// Gives every key back, so the app underneath has them again.
    func unregister() {
        for reference in registrations.values {
            UnregisterEventHotKey(reference)
        }
        registrations.removeAll()
    }

    private func installHandler() {
        guard handler == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            previewHotkeyEventHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &handler
        )
    }

    /// Runs the action an id stands for; false when the id is not one of ours.
    fileprivate func handle(_ id: EventHotKeyID) -> Bool {
        guard id.signature == Self.signature else { return false }
        switch id.id {
        case Action.file.rawValue:
            onFile?()
        case Action.copy.rawValue:
            onCopy?()
        case (Action.slot.rawValue + 1)...(Action.slot.rawValue + 5):
            onSlot?(Int(id.id - Action.slot.rawValue))
        default:
            return false
        }
        return true
    }
}

/// Carbon calls this on the main thread, which `assumeIsolated` states to the compiler.
private let previewHotkeyEventHandler: EventHandlerUPP = { _, event, userData in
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
    let hotkeys = Unmanaged<PreviewHotkeys>.fromOpaque(userData).takeUnretainedValue()
    return MainActor.assumeIsolated {
        hotkeys.handle(id) ? noErr : OSStatus(eventNotHandledErr)
    }
}
