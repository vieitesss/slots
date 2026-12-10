import CoreGraphics
import Foundation

actor FlattenedCache {
    static let shared = FlattenedCache()

    enum Seam: Sendable {
        case rendered
        case superseded
    }

    static let fileName = Storage.flattenedName
    private static let shotFileName = "shot.json"

    private struct Render {
        let id: UUID
        let task: Task<Data, Error>
    }

    private var renders: [URL: Render] = [:]
    private var seam: (url: URL, hold: @Sendable (Seam, URL) async -> Void)?

    func holdSeam(for url: URL, _ hold: @escaping @Sendable (Seam, URL) async -> Void) {
        seam = (url.standardizedFileURL, hold)
    }

    func holdSeam() {
        seam = nil
    }

    private func held(at url: URL) -> (@Sendable (Seam, URL) async -> Void)? {
        guard let seam, seam.url == url.standardizedFileURL else { return nil }
        return seam.hold
    }

    func png(for shot: Shot, in folder: URL, force: Bool = false) async throws -> Data {
        let url = folder.appending(path: Self.fileName)
        let running = renders[url]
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

    func finish(_ jobs: [(shot: Shot, folder: URL)]) async {
        for job in jobs {
            _ = try? await png(for: job.shot, in: job.folder)
        }
    }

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

    private static func isUpToDate(_ url: URL, for shot: Shot, in folder: URL) -> Bool {
        guard let cached = modified(url) else { return false }
        return [folder.appending(path: Self.shotFileName), folder.appending(path: shot.original)]
            .allSatisfy { (modified($0) ?? .distantPast) <= cached }
    }

    private static func modified(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }
}
