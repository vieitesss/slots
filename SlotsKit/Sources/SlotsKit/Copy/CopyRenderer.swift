import CoreGraphics
import Foundation

/// Draws a Copy's PNGs away from the main actor: the flattened image, its Comment band, then bytes.
enum CopyRenderer {
    /// One file to write: the flattened image's bytes and the band to draw below them.
    struct Input: Sendable {
        let png: Data
        let band: CommentBand?
    }

    /// The PNG bytes of every file, in the order given, or the Shot it failed on.
    static func pngs(for inputs: [Input], ids: [Shot.ID]) async throws -> [Data] {
        try await Task.detached(priority: .userInitiated) {
            try draw(inputs, ids: ids)
        }.value
    }

    private static func draw(_ inputs: [Input], ids: [Shot.ID]) throws -> [Data] {
        try inputs.enumerated().map { index, input in
            guard let image = Renderer.image(from: input.png) else {
                throw RenderError.cannotRender(ids[index])
            }
            // A file with no band is the flattened image as it is, byte for byte.
            guard let band = input.band, band.hasContent else { return input.png }
            guard let composed = band.drawn(below: image), let data = Renderer.pngData(composed) else {
                throw RenderError.cannotRender(ids[index])
            }
            return data
        }
    }
}
