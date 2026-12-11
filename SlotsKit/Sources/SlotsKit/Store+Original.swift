import CoreGraphics
import Foundation

extension Store {
    /// The Shot's original at its captured pixel size, for reading what is drawn in it.
    public func originalImage(for id: Shot.ID) async throws -> CGImage {
        guard let shot = shots[id] else { throw RenderError.unknownShot(id) }
        return try await originalImage(
            for: id,
            maxPixelSize: Int(max(shot.pixelSize.width, shot.pixelSize.height).rounded())
        )
    }

    /// The Shot's original, downsampled so its longest side is `maxPixelSize`.
    ///
    /// It is not `flattened.png`: the Markup is not drawn into this image, so a mark stays editable
    /// over the capture it was drawn on (ADR 0003).
    public func originalImage(for id: Shot.ID, maxPixelSize: Int) async throws -> CGImage {
        guard let shot = shots[id] else { throw RenderError.unknownShot(id) }
        let url = storage.shotDirectory(id).appending(path: shot.original)
        let data: Data
        do {
            data = try await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: url)
            }.value
        } catch {
            throw RenderError.cannotRender(id)
        }
        guard let image = Renderer.downsample(data, maxPixelSize: maxPixelSize) else {
            throw RenderError.cannotRender(id)
        }
        return image
    }
}
