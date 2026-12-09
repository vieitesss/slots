import Testing

@testable import SlotsKit

/// Which key does what in the editor, given the text it types into (spec 24, stories 41 and 68).
@Suite("Editor key rules")
struct EditorKeyRulesTests {
    private func action(_ key: EditorKey, _ state: EditorKeyState) -> EditorAction {
        EditorKeyRules.action(for: key, in: state)
    }

    @Test("Copy copies the Shot and closes the editor")
    func copyCopiesAndCloses() {
        #expect(action(.copy, EditorKeyState()) == .copyAndDone)
    }

    @Test("Copy is the text view's while the text being typed in has a selection")
    func copyDefersToASelection() {
        #expect(action(.copy, EditorKeyState(hasSelectedText: true)) == .none)
    }
}
