import AppKit
import Carbon.HIToolbox

/// They are Carbon Hot keys, the same mechanism the Capture and Open palette Hotkeys
/// use, and for the same reason: Carbon delivers them whatever app is frontmost, so the
/// Preview never asks Slots to activate or to take keyboard focus (ADR 0006).
@MainActor
final class PreviewHotkeys {
    var onFile: (() -> Void)?
    var onCopy: (() -> Void)?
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

    private enum Action: UInt32 {
        case file = 1
        case copy = 2
        case slot = 10
    }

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
