import Foundation

/// The Copies the panel's own drags render.
///
/// macOS asks for a drag's file more than once, sometimes after the drag itself has ended: every
/// request for one thing of one drag is given the Copy the first request made, whether it comes at
/// once, later, or after the drag is over. What became of the drag decides whether that Copy stays
/// — one another app took is kept, and one a drag inside the panel, or a cancel, rendered is thrown
/// away, including a render that only finishes afterwards.
@MainActor
public final class DragCopies<Key: Hashable> {
    private static var remembered: Int { 2 }

    private enum Verdict {
        case kept
        case thrownAway
    }

    private struct Drag {
        var renders: [Key: Task<[URL], any Error>] = [:]
        var rendering = 0
        var files: [URL] = []
        var verdict: Verdict?
    }

    private var drags: [Int: Drag] = [:]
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
/// which ended inside the panel or was cancelled.
public enum DragCopyError: Error {
    case thrownAway
}
