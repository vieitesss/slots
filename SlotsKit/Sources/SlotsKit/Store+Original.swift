import CoreGraphics
import Foundation

/// The Shot's untouched capture, reached through the Store the editor draws it with.
extension Store {
    /// The Shot's original, downsampled so its longest side is `maxPixelSize`: the image the
    /// editor draws its Markup over, and the one a Loupe magnifies.
    ///
    /// It is not `flattened.png`: the Markup is not drawn into this image, so a mark stays
    /// editable over the capture it was drawn on, even after the Shot is saved (ADR 0003,
    /// spec 24, story 62).
    public func originalImage(for id: Shot.ID, maxPixelSize: Int) async throws -> CGImage {
        guard let shot = shots[id] else { throw RenderError.unknownShot(id) }
        let url = storage.shotDirectory(id).appending(path: shot.original)
        // The read is the off-main work a render does, so the editor never stalls on a capture.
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
