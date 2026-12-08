import CoreGraphics
import Foundation

/// Every Shot's `flattened.png`, rendered away from the main actor.
///
/// One render runs per cache file at a time, so a Copy that arrives while a Shot is being
/// re-rendered waits for that render instead of reading the file the edit is about to replace.
actor FlattenedCache {
    static let shared = FlattenedCache()

    /// The cache file's name inside a Shot's folder.
    static let fileName = "flattened.png"
    /// The Shot's own file: the cache is out of date when it is older than this.
    private static let shotFileName = "shot.json"

    private struct Render {
        let id: UUID
        let task: Task<Data, Error>
    }

    private var renders: [URL: Render] = [:]

    /// The Shot's cache bytes, rendering them first if the file is missing or out of date.
    ///
    /// `force` is for a change that has not reached disk yet: a render that was already running
    /// saw the Shot before that change, so another one has to follow it.
    func png(for shot: Shot, in folder: URL, force: Bool = false) async throws -> Data {
        let url = folder.appending(path: Self.fileName)
        if let running = renders[url] {
            let pending = try await running.task.value
            if !force { return pending }
        } else if !force, Self.isUpToDate(url, for: shot, in: folder), let cached = try? Data(contentsOf: url) {
            return cached
        }

        let render = Render(id: UUID(), task: Task { try Self.render(shot, in: folder, to: url) })
        renders[url] = render
        do {
            let data = try await render.task.value
            forget(render, at: url)
            return data
        } catch {
            forget(render, at: url)
            throw error
        }
    }

    /// Renders every Shot that needs it and waits for the ones still running.
    func finish(_ jobs: [(shot: Shot, folder: URL)]) async {
        for job in jobs {
            _ = try? await png(for: job.shot, in: job.folder)
        }
    }

    /// A render that is no longer the current one for its file leaves it alone.
    private func forget(_ render: Render, at url: URL) {
        if renders[url]?.id == render.id {
            renders[url] = nil
        }
    }

    private static func render(_ shot: Shot, in folder: URL, to url: URL) throws -> Data {
        let original = folder.appending(path: shot.original)
        guard let data = try? Data(contentsOf: original),
              let image = Renderer.image(from: data),
              let flattened = Renderer.render(shot, original: image),
              let png = Renderer.pngData(flattened)
        else { throw RenderError.cannotRender(shot.id) }
        try png.write(to: url, options: .atomic)
        return png
    }

    /// A cache is out of date when the Shot or its capture is newer than it.
    private static func isUpToDate(_ url: URL, for shot: Shot, in folder: URL) -> Bool {
        guard let cached = modified(url) else { return false }
        return [folder.appending(path: Self.shotFileName), folder.appending(path: shot.original)]
            .allSatisfy { (modified($0) ?? .distantPast) <= cached }
    }

    private static func modified(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }
}
