import Testing

@testable import SlotsKit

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
