import Foundation
import Observation

@MainActor
@Observable
final class HotkeySettings {
    private(set) var capture: Hotkey
    private(set) var openPalette: Hotkey?

    @ObservationIgnored private let defaults: UserDefaults

    private enum Name: String {
        case capture = "hotkeys.capture"
        case openPalette = "hotkeys.openPalette"
    }

    private enum Saved: Codable {
        case hotkey(Hotkey)
        case cleared
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if case .hotkey(let hotkey)? = Self.saved(.capture, in: defaults) {
            capture = hotkey
        } else {
            capture = .defaultCapture
        }
        switch Self.saved(.openPalette, in: defaults) {
        case .hotkey(let hotkey)?: openPalette = hotkey
        case .cleared?: openPalette = nil
        case nil: openPalette = .defaultOpenPalette
        }
    }

    func hotkey(for action: HotkeyAction) -> Hotkey? {
        switch action {
        case .capture: capture
        case .openPalette: openPalette
        }
    }

    func setCapture(_ hotkey: Hotkey) {
        capture = hotkey
        save(.hotkey(hotkey), as: .capture)
    }

    func setOpenPalette(_ hotkey: Hotkey?) {
        openPalette = hotkey
        save(hotkey.map(Saved.hotkey) ?? .cleared, as: .openPalette)
    }

    private func save(_ saved: Saved, as name: Name) {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        defaults.set(data, forKey: name.rawValue)
    }

    private static func saved(_ name: Name, in defaults: UserDefaults) -> Saved? {
        guard let data = defaults.data(forKey: name.rawValue) else { return nil }
        return try? JSONDecoder().decode(Saved.self, from: data)
    }
}
