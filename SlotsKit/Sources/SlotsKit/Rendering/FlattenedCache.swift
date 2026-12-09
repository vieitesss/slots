import CoreGraphics
import Foundation

/// Every Shot's `flattened.png`, rendered away from the main actor.
///
/// One render runs per cache file at a time, so a Copy that arrives while a Shot is being
/// re-rendered waits for that render instead of reading the file the edit is about to replace.
actor FlattenedCache {
    static let shared = FlattenedCache()

    /// A point a test can hold the cache at, so it can put a request inside a window the app
    /// cannot create on demand. The app never holds the cache.
    enum Seam: Sendable {
        /// A render has its bytes and is about to write them to the cache file.
        case rendered
        /// A forced call has replaced the render it found and is about to wait for the new one.
        case superseded
    }

    /// The cache file's name inside a Shot's folder. `Storage` owns the folder layout.
    static let fileName = Storage.flattenedName
    /// The Shot's own file: the cache is out of date when it is older than this.
    private static let shotFileName = "shot.json"

    private struct Render {
        let id: UUID
        let task: Task<Data, Error>
    }

    private var renders: [URL: Render] = [:]
    private var seam: (url: URL, hold: @Sendable (Seam, URL) async -> Void)?

    /// Holds the cache at each `Seam` for one cache file, so a test's hold never reaches another
    /// Store's render. Nil in the app.
    func holdSeam(for url: URL, _ hold: @escaping @Sendable (Seam, URL) async -> Void) {
        seam = (url.standardizedFileURL, hold)
    }

    /// Stops holding the cache, as a test leaves its seam behind.
    func holdSeam() {
        seam = nil
    }

    /// The hold for this cache file, if a test asked for this one.
    private func held(at url: URL) -> (@Sendable (Seam, URL) async -> Void)? {
        guard let seam, seam.url == url.standardizedFileURL else { return nil }
        return seam.hold
    }

    /// The Shot's cache bytes, rendering them first if the file is missing or out of date.
    ///
    /// `force` is for a change that has not reached disk yet: a render that was already running
    /// saw the Shot before that change, so another one has to follow it.
    func png(for shot: Shot, in folder: URL, force: Bool = false) async throws -> Data {
        let url = folder.appending(path: Self.fileName)
        let running = renders[url]
        // A plain call waits for the render already running; a forced one replaces it.
        if !force, let running { return try await running.task.value }
        if !force, Self.isUpToDate(url, for: shot, in: folder), let cached = try? Data(contentsOf: url) {
            return cached
        }

        // Registered before the wait: a caller that arrives while the render being replaced is
        // still running has to wait for this one, which sees the change the other one could not.
        let superseded = running?.task
        let seam = held(at: url)
        let render = Render(id: UUID(), task: Task { @Sendable in
            _ = try? await superseded?.value
            return try await Self.flatten(shot, in: folder, to: url, seam: seam)
        })
        renders[url] = render
        if superseded != nil { await seam?(.superseded, url) }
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

    private static func flatten(
        _ shot: Shot,
        in folder: URL,
        to url: URL,
        seam: (@Sendable (Seam, URL) async -> Void)?
    ) async throws -> Data {
        let original = folder.appending(path: shot.original)
        guard let data = try? Data(contentsOf: original),
              let image = Renderer.image(from: data),
              let flattened = Renderer.render(shot, original: image),
              let png = Renderer.pngData(flattened)
        else { throw RenderError.cannotRender(shot.id) }
        await seam?(.rendered, url)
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
