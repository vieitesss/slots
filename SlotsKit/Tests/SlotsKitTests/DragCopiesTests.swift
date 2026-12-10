import Foundation
import Testing

@testable import SlotsKit

@MainActor
struct DragCopiesTests {
    let png = URL(fileURLWithPath: "/copies/shots/slot-1.png")
    let other = URL(fileURLWithPath: "/copies/other/slot-1.png")

    @Test func aCopyOneAnotherAppTookIsHandedOverAgainOnceTheDragHasEnded() async throws {
        var thrownAway: [[URL]] = []
        let copies = DragCopies<Int>(discard: { thrownAway.append($0) })
        var renders = 0

        let first = try await copies.files(of: 1, drag: 1) {
            renders += 1
            return [png]
        }
        copies.end(drag: 1, kept: true)
        // macOS reads a drag's file again after the drop, which must be the Copy the drag made.
        let again = try await copies.files(of: 1, drag: 1) {
            renders += 1
            return [other]
        }

        #expect(first == [png])
        #expect(again == [png])
        #expect(renders == 1)
        #expect(thrownAway.isEmpty)
    }

    @Test func twoRequestsAtOnceAreGivenTheOneCopyBeingRendered() async throws {
        let copies = DragCopies<Int>(discard: { _ in })
        var renders = 0
        let rendering = Signal()
        let rendered = Signal()
        let asked = Signal()

        let first = Task { @MainActor in
            try await copies.files(of: 1, drag: 1) {
                renders += 1
                rendering.fire()
                await rendered.wait()
                return [png]
            }
        }
        await rendering.wait()
        let second = Task { @MainActor in
            asked.fire()
            return try await copies.files(of: 1, drag: 1) {
                renders += 1
                return [other]
            }
        }
        await asked.wait()
        rendered.fire()

        #expect(try await first.value == [png])
        #expect(try await second.value == [png])
        #expect(renders == 1)
    }

    @Test func aCopyThatFinishesAfterItsDragWasThrownAwayGoesWithIt() async throws {
        var thrownAway: [[URL]] = []
        let copies = DragCopies<Int>(discard: { thrownAway.append($0) })
        let rendering = Signal()
        let rendered = Signal()

        let request = Task { @MainActor in
            try await copies.files(of: 1, drag: 1) {
                rendering.fire()
                await rendered.wait()
                return [png]
            }
        }
        await rendering.wait()
        copies.end(drag: 1, kept: false)
        rendered.fire()

        await #expect(throws: DragCopyError.thrownAway) { try await request.value }
        #expect(thrownAway == [[png]])
    }

    @Test func aSlotDragsCopyGoesWithTheDragWhenNoOtherAppTookIt() async throws {
        var thrownAway: [[URL]] = []
        let copies = DragCopies<Int>(discard: { thrownAway.append($0) })
        let first = URL(fileURLWithPath: "/copies/slot/slot-1-1.png")
        let second = URL(fileURLWithPath: "/copies/slot/slot-1-2.png")
        var renders = 0

        let asked = try await copies.files(of: 1, drag: 1) {
            renders += 1
            return [first, second]
        }
        let again = try await copies.files(of: 1, drag: 1) {
            renders += 1
            return [first, second]
        }
        copies.end(drag: 1, kept: false)

        #expect(asked == [first, second])
        #expect(again == [first, second])
        #expect(renders == 1)
        #expect(thrownAway == [[first, second]])
        await #expect(throws: DragCopyError.thrownAway) {
            try await copies.files(of: 1, drag: 1) { [first, second] }
        }
        #expect(renders == 1)
    }
}

@MainActor
final class Signal {
    private var waiting: CheckedContinuation<Void, Never>?
    private var fired = false

    func fire() {
        guard let waiting else {
            fired = true
            return
        }
        self.waiting = nil
        waiting.resume()
    }

    func wait() async {
        guard !fired else { return }
        await withCheckedContinuation { waiting = $0 }
    }
}
