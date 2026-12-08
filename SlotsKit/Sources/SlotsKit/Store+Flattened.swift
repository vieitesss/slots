import CoreGraphics
import Foundation

/// The flattened image and its cache, reached through the Store the editor and Copy use.
extension Store {
    /// The Shot's `flattened.png`: its Markup drawn into the capture and its crop applied.
    ///
    /// A render still running for this Shot is waited for rather than read from the file, so a
    /// Copy that arrives right after an edit never picks up the stale image.
    public func flattenedPNG(for id: Shot.ID) async throws -> Data {
        guard let shot = shots[id] else { throw RenderError.unknownShot(id) }
        // A refresh made just before this read is the render this read wants: waiting for its
        // handle here, on the main actor, is what keeps the read from reaching the cache first
        // and being served by the render the refresh replaced.
        if let refresh = refreshes[id] { await refresh.value }
        return try await FlattenedCache.shared.png(for: shot, in: storage.shotDirectory(id))
    }

    /// A palette thumbnail: `flattened.png` downsampled to `maxPixelSize`. No file is written.
    public func thumbnail(for id: Shot.ID, maxPixelSize: Int) async throws -> CGImage {
        guard let image = Renderer.downsample(try await flattenedPNG(for: id), maxPixelSize: maxPixelSize) else {
            throw RenderError.cannotRender(id)
        }
        return image
    }

    /// Re-renders the Shot's `flattened.png` off the main actor after a saved change.
    ///
    /// The cache is dropped at once, so a Copy that arrives before the new render registers
    /// renders the Shot itself instead of reading the file the change just outdated. The render
    /// is forced because the change may not have reached `shot.json` yet.
    public func reflatten(_ id: Shot.ID) {
        guard let shot = shots[id] else { return }
        let folder = storage.shotDirectory(id)
        try? FileManager.default.removeItem(at: folder.appending(path: FlattenedCache.fileName))
        let refresh = Task { _ = try? await FlattenedCache.shared.png(for: shot, in: folder, force: true) }
        refreshes[id] = refresh
        // Held only while it runs: a later read waits for this render, then the handle goes.
        Task { [weak self] in
            await refresh.value
            self?.forgetRefresh(refresh, for: id)
        }
    }

    /// Drops a finished refresh, unless a newer one for the same Shot has replaced it.
    private func forgetRefresh(_ refresh: Task<Void, Never>, for id: Shot.ID) {
        if refreshes[id] == refresh { refreshes[id] = nil }
    }

    /// Renders every Shot whose cache is missing or out of date, and waits for the rest.
    ///
    /// Copy Slot calls this before it reads any image.
    public func flattenAllShots() async {
        // A refresh still in flight is waited for first, so this sees every render it started.
        for refresh in Array(refreshes.values) { await refresh.value }
        let jobs = shots.map { (shot: $0.value, folder: storage.shotDirectory($0.key)) }
        await FlattenedCache.shared.finish(jobs)
    }

    /// On load: brings every Shot's cache up to date without waiting for it.
    func scheduleFlattenedRebuild() {
        for (id, shot) in shots {
            let folder = storage.shotDirectory(id)
            Task { _ = try? await FlattenedCache.shared.png(for: shot, in: folder) }
        }
    }
}
