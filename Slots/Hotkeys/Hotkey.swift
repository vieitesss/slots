import Foundation

/// The two actions a Hotkey runs. The raw values are the ids Carbon tags them with.
enum HotkeyAction: UInt32, CaseIterable, Sendable {
    case capture = 1
    case openPalette = 2

    /// The action's name as the recorder and the refusal explain it.
    var name: String {
        switch self {
        case .capture: "Capture"
        case .openPalette: "Open palette"
        }
    }
}

/// A system-wide keyboard shortcut: one virtual key plus the modifiers held with it.
struct Hotkey: Hashable, Codable, Sendable {
    /// Carbon's modifier masks, so `RegisterEventHotKey` takes the raw value as it is.
    struct Modifiers: OptionSet, Hashable, Codable, Sendable {
        let rawValue: Int

        static let command = Modifiers(rawValue: 0x0100)
        static let shift = Modifiers(rawValue: 0x0200)
        static let option = Modifiers(rawValue: 0x0800)
        static let control = Modifiers(rawValue: 0x1000)
    }

    /// The key as the binding prints it, kept beside the virtual key code.
    enum Key: Hashable, Codable, Sendable {
        case character(String)
        case function(Int)
    }

    /// The virtual key code, which is what Carbon registers: `kVK_ANSI_1` is 18, `kVK_ANSI_2` is 19.
    var keyCode: UInt32
    var key: Key
    var modifiers: Modifiers

    static let defaultCapture = Hotkey(
        keyCode: 19,
        key: .character("2"),
        modifiers: [.command, .shift]
    )
    static let defaultOpenPalette = Hotkey(
        keyCode: 18,
        key: .character("1"),
        modifiers: [.command, .shift]
    )

    /// `⌘⇧2`, with the modifiers in the order macOS prints them.
    var display: String {
        var text = ""
        if modifiers.contains(.command) { text += "⌘" }
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        switch key {
        case .character(let character): text += character.uppercased()
        case .function(let number): text += "F\(number)"
        }
        return text
    }

    /// The reason Slots refuses this shortcut, or nil when it can register it.
    ///
    /// Since macOS 15 a shortcut whose only modifiers are `⇧` and/or `⌥` fails to
    /// register, so it must hold `⌘` or `⌃`, or be a bare F1–F20.
    var refusal: String? {
        if case .character(let character) = key, !Self.prints(character) {
            return "Press a printable key."
        }
        if modifiers.contains(.command) || modifiers.contains(.control) { return nil }
        if case .function(let number) = key, modifiers.isEmpty, (1...20).contains(number) { return nil }
        return "Add ⌘ or ⌃, or press a bare F1–F20."
    }

    /// Whether the character has something to show beside its modifiers: a key
    /// that is empty, only whitespace, or a control character prints a broken display.
    private static func prints(_ character: String) -> Bool {
        guard !character.isEmpty, !character.allSatisfy({ $0.isWhitespace }) else { return false }
        return !character.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
}
