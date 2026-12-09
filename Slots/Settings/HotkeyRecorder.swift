import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The Hotkey recorder: a click starts it, and the next key press becomes the binding.
///
/// The press is read with a local event monitor, which sees the key before the window
/// does, and the live Hotkeys stand down for as long as the recorder listens: a
/// registered Hotkey is handled before any window sees its key, so without that a
/// press of `⌘⇧2` would capture instead of becoming the new binding.
///
/// A shortcut Slots won't register saves nothing. The recorder says why in one line
/// and keeps listening, so the next press can still be the binding.
struct HotkeyRecorder: View {
    let action: HotkeyAction
    let hotkeys: Hotkeys
    /// Which recorder of a group is listening. One at a time: two listening would make
    /// one press two bindings.
    @Binding var recording: HotkeyAction?

    @Environment(\.controlActiveState) private var controlActiveState

    /// Why the last press was refused, or nil when there is nothing to explain.
    @State private var hint: String?
    /// The system's symbolic Hotkeys, read once when the recording starts: they don't
    /// change under a key press, and a read per press would be a defaults read too many.
    @State private var systemHotkeys: [SymbolicHotkeys.Entry] = []
    @State private var monitor: Any?

    private var isRecording: Bool { recording == action }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            field
            if let hint {
                Text(hint)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 220, alignment: .trailing)
            }
        }
        // A recorder left listening while its window goes away would keep the Hotkeys
        // down for the rest of the session.
        .onDisappear { stop() }
        // The keys belong to whatever the user switched to, so a recording ends there.
        .onChange(of: controlActiveState) { _, state in
            guard state != .key else { return }
            stop()
        }
    }

    /// The binding as the button prints it, or the invitation while recording.
    private var title: String {
        if isRecording { return "Press keys…" }
        return hotkeys.settings.hotkey(for: action)?.display ?? "Off"
    }

    private var field: some View {
        Button {
            if isRecording {
                cancel()
            } else {
                begin()
            }
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .monospaced()
                .foregroundStyle(isRecording ? Color.accentColor : .primary)
                .frame(minWidth: 72)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isRecording ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.12))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isRecording ? Color.accentColor : Color.secondary.opacity(0.25),
                            lineWidth: 1
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(recording != nil && !isRecording)
        .help(isRecording ? "Press the shortcut, or Esc to cancel." : "Click to record a new shortcut.")
    }

    // MARK: - Recording

    private func begin() {
        guard recording == nil else { return }
        hint = nil
        systemHotkeys = SymbolicHotkeys.current()
        recording = action
        hotkeys.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // AppKit calls a local monitor on the main thread, which is where the
            // recorder's state lives. A swallowed event (nil) is what keeps `⌘Q` from
            // quitting Slots while its own replacement is being pressed.
            MainActor.assumeIsolated { record(event) }
            return nil
        }
    }

    /// Esc ends the recording. Everything else is a candidate binding.
    private func record(_ event: NSEvent) {
        guard event.keyCode != UInt16(kVK_Escape) else {
            cancel()
            return
        }
        let hotkey = Self.hotkey(from: event)
        if let refusal = hotkey.refusal {
            hint = refusal
            return
        }
        if let owner = SymbolicHotkeys.conflict(for: hotkey, in: systemHotkeys) {
            hint = "\(hotkey.display) is used by \(owner)."
            return
        }
        recording = nil
        removeMonitor()
        // The binding is saved while the Hotkeys are still down, and they come back on
        // it: nothing fires between the press and the resume.
        hint = hotkeys.rebind(action, to: hotkey)
        hotkeys.resume()
    }

    private func cancel() {
        hint = nil
        stop()
    }

    /// Ends the recording, if this recorder is the one running, and gives the Hotkeys back.
    private func stop() {
        guard isRecording else { return }
        recording = nil
        removeMonitor()
        hotkeys.resume()
    }

    private func removeMonitor() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
    }

    // MARK: - Reading a press

    /// The shortcut an event stands for: its virtual key code, what presses it, and
    /// the modifiers held with it.
    static func hotkey(from event: NSEvent) -> Hotkey {
        Hotkey(
            keyCode: UInt32(event.keyCode),
            key: key(for: event.keyCode),
            modifiers: modifiers(from: event.modifierFlags)
        )
    }

    private static func key(for keyCode: UInt16) -> Hotkey.Key {
        if let number = functionKeys[keyCode] { return .function(number) }
        return .character(character(for: keyCode) ?? "")
    }

    /// The modifiers a Hotkey keeps. Caps Lock, Fn, and the rest are not part of a
    /// binding, and Carbon never registers them.
    private static func modifiers(from flags: NSEvent.ModifierFlags) -> Hotkey.Modifiers {
        var modifiers: Hotkey.Modifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        return modifiers
    }

    /// The character the key prints with no modifiers, so `⇧2` reads `⌘⇧2` and not
    /// `⌘⇧@`. It asks the user's keyboard layout, so a binding reads how that key
    /// prints on their keyboard.
    private static func character(for keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 8)
        let status = data.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return OSStatus(paramErr)
            }
            return UCKeyTranslate(
                layout,
                keyCode,
                UInt16(kUCKeyActionDisplay),
                0,
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKeyState,
                characters.count,
                &length,
                &characters
            )
        }
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: characters, count: length)
    }

    /// F1 through F20 by virtual key code. The codes are not in order, so the table is
    /// the only way to tell a function key from a letter that shares its press.
    private static let functionKeys: [UInt16: Int] = [
        UInt16(kVK_F1): 1,
        UInt16(kVK_F2): 2,
        UInt16(kVK_F3): 3,
        UInt16(kVK_F4): 4,
        UInt16(kVK_F5): 5,
        UInt16(kVK_F6): 6,
        UInt16(kVK_F7): 7,
        UInt16(kVK_F8): 8,
        UInt16(kVK_F9): 9,
        UInt16(kVK_F10): 10,
        UInt16(kVK_F11): 11,
        UInt16(kVK_F12): 12,
        UInt16(kVK_F13): 13,
        UInt16(kVK_F14): 14,
        UInt16(kVK_F15): 15,
        UInt16(kVK_F16): 16,
        UInt16(kVK_F17): 17,
        UInt16(kVK_F18): 18,
        UInt16(kVK_F19): 19,
        UInt16(kVK_F20): 20,
    ]
}
