import Foundation

/// The system's own symbolic Hotkeys, so the recorder can refuse them and name their owner.
///
/// They live in the `com.apple.symbolichotkeys` defaults domain, under
/// `AppleSymbolicHotKeys`, keyed by symbolic hotkey id.
enum SymbolicHotkeys {
    /// One enabled entry from the domain.
    struct Entry: Equatable, Sendable {
        var keyCode: UInt32
        var modifiers: Hotkey.Modifiers
        /// The macOS feature that owns it, or nil for entries Slots can't name.
        var owner: String?
    }

    static let domain = "com.apple.symbolichotkeys"

    /// The enabled entries. An unreadable domain yields none, so recording stays possible.
    static func current(defaults: UserDefaults? = nil) -> [Entry] {
        let defaults = defaults ?? UserDefaults(suiteName: domain)
        guard let apple = defaults?.dictionary(forKey: "AppleSymbolicHotKeys") else { return [] }
        return entries(from: apple)
    }

    /// The owner of the enabled entry `hotkey` matches, or nil when the system holds no such shortcut.
    static func conflict(for hotkey: Hotkey, in entries: [Entry]) -> String? {
        guard let match = entries.first(where: {
            $0.keyCode == hotkey.keyCode && $0.modifiers == hotkey.modifiers
        }) else { return nil }
        return match.owner ?? "macOS"
    }

    /// Reads the enabled entries out of the `AppleSymbolicHotKeys` dictionary.
    ///
    /// A parameter triple is `(character, virtual key code, NSEvent modifier flags)`;
    /// a disabled entry is not a conflict, because macOS never fires it.
    static func entries(from apple: [String: Any]) -> [Entry] {
        apple.compactMap { id, value in
            guard let value = value as? [String: Any], isEnabled(value) else { return nil }
            guard let shortcut = value["value"] as? [String: Any],
                  let parameters = shortcut["parameters"] as? [Any], parameters.count >= 3,
                  let keyCode = number(parameters[1]), let flags = number(parameters[2])
            else { return nil }
            return Entry(
                keyCode: keyCode,
                modifiers: modifiers(fromEventFlags: flags),
                owner: owners[id]
            )
        }
    }

    /// The macOS features Slots can name. An id missing here still conflicts, as "macOS".
    private static let owners: [String: String] = [
        "28": "Save picture of screen as a file",
        "29": "Copy picture of screen to the clipboard",
        "30": "Save picture of selected area as a file",
        "31": "Copy picture of selected area to the clipboard",
        "60": "Select the previous input source",
        "61": "Select next source in input menu",
        "64": "Spotlight search",
        "65": "Spotlight window",
    ]

    /// NSEvent's flags: `⇧` `0x2_0000`, `⌃` `0x4_0000`, `⌥` `0x8_0000`, `⌘` `0x10_0000`.
    private static func modifiers(fromEventFlags flags: UInt32) -> Hotkey.Modifiers {
        var modifiers: Hotkey.Modifiers = []
        if flags & 0x10_0000 != 0 { modifiers.insert(.command) }
        if flags & 0x4_0000 != 0 { modifiers.insert(.control) }
        if flags & 0x8_0000 != 0 { modifiers.insert(.option) }
        if flags & 0x2_0000 != 0 { modifiers.insert(.shift) }
        return modifiers
    }

    private static func isEnabled(_ value: [String: Any]) -> Bool {
        guard let enabled = value["enabled"] as? NSNumber else { return false }
        return enabled.boolValue
    }

    private static func number(_ value: Any) -> UInt32? {
        (value as? NSNumber).map { UInt32(truncatingIfNeeded: $0.intValue) }
    }
}
