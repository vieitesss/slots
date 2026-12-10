import Foundation

/// The Copies the panel's own drags render (spec 24, Drag-out).
///
/// A drag's file is rendered when a drop asks for one, and macOS asks for it more than once,
/// sometimes after the drag itself has ended: every request for one thing of one drag is given the
/// Copy the first request made, whether it comes at once, later, or after the drag is over. What
/// became of the drag decides whether that Copy stays — one another app took is kept, and one a
/// drag inside the panel, or a cancel, rendered is thrown away, including a render that only
/// finishes afterwards.
///
/// The type holds the bookkeeping and nothing else: what throwing a Copy away is comes from the
/// panel, so its rules are checked without a Copy on disk.
@MainActor
public final class DragCopies<Key: Hashable> {
    /// How many drags back something never rendered can still be rendered for: a request that
    /// comes a drag or two later belongs to a drag whose Copy never came.
    private static var remembered: Int { 2 }

    /// What became of a drag: nothing at all until it ends.
    private enum Verdict {
        case kept
        case thrownAway
    }

    /// One drag's renders, and the files they made.
    private struct Drag {
        /// The render each thing the drag carries is given, by what names it: a Shot for a card's
        /// drag, and the Slot for a chip's, which renders every file of the Slot at once.
        var renders: [Key: Task<[URL], any Error>] = [:]
        /// How many of this drag's renders have still to finish.
        var rendering = 0
        /// The files the drag has rendered, which go with it if the drag does.
        var files: [URL] = []
        var verdict: Verdict?
    }

    private var drags: [Int: Drag] = [:]
    /// What throwing a Copy away is: the panel removes the folder it was written in.
    private let discard: ([URL]) -> Void

    public init(discard: @escaping ([URL]) -> Void) {
        self.discard = discard
    }

    /// A new drag, the only one from now on that can be rendered for. A drag nothing was ever
    /// rendered for, two drags back or more, goes: its Copy never came.
    public func start(drag number: Int) {
        drags = drags.filter { key, drag in
            key >= number - Self.remembered || drag.rendering > 0 || !drag.files.isEmpty
        }
    }

    /// The Copy for one thing a drag carries, rendered once: every request for the same thing of
    /// the same drag — one at a time, or several at once, while the drag is under way or after it
    /// has ended — is given what its one render made. A drag that was thrown away leaves nothing
    /// to hand over.
    public func files(
        of key: Key,
        drag number: Int,
        render: @MainActor @escaping () async throws -> [URL]
    ) async throws -> [URL] {
        guard drags[number]?.verdict != .thrownAway else { throw DragCopyError.thrownAway }
        let rendering = renderTask(of: key, drag: number, render: render)
        let files: [URL]
        do {
            files = try await rendering.value
        } catch {
            // The render made nothing, so the next request for it starts another.
            forgetRender(of: key, drag: number)
            throw error
        }
        guard drags[number]?.verdict != .thrownAway else { throw DragCopyError.thrownAway }
        return files
    }

    /// The drag ended, and whether another app took its frame: the Copy another app took stays,
    /// and the one a drag inside the panel, or a cancel, rendered goes now — or, if its render has
    /// still to finish, as soon as it does.
    public func end(drag number: Int, kept: Bool) {
        var drag = drags[number] ?? Drag()
        drag.verdict = kept ? .kept : .thrownAway
        if !kept, !drag.files.isEmpty {
            discard(drag.files)
            drag.files = []
        }
        drags[number] = drag
    }

    /// The render of one of a drag's things, made once: a request that comes while the render is
    /// under way waits on the same one instead of starting another.
    private func renderTask(
        of key: Key,
        drag number: Int,
        render: @MainActor @escaping () async throws -> [URL]
    ) -> Task<[URL], any Error> {
        if let rendering = drags[number]?.renders[key] { return rendering }
        var drag = drags[number] ?? Drag()
        let rendering = Task { [weak self] in
            defer { self?.finishRender(drag: number) }
            let files = try await render()
            self?.render(files, drag: number)
            return files
        }
        drag.renders[key] = rendering
        drag.rendering += 1
        drags[number] = drag
        return rendering
    }

    /// A drag's render finished, and its files stay with the drag unless it was thrown away while
    /// they were being written, in which case they go now.
    private func render(_ files: [URL], drag number: Int) {
        guard var drag = drags[number] else { return }
        if drag.verdict == .thrownAway {
            discard(files)
        } else {
            drag.files += files
        }
        drags[number] = drag
    }

    private func finishRender(drag number: Int) {
        guard var drag = drags[number] else { return }
        drag.rendering -= 1
        drags[number] = drag
    }

    private func forgetRender(of key: Key, drag number: Int) {
        drags[number]?.renders[key] = nil
    }
}

/// Why a drag's file could not be handed over: the Copy it would have given went with the drag,
/// which ended inside the panel or was cancelled (spec 24, Drag-out).
public enum DragCopyError: Error {
    case thrownAway
}
