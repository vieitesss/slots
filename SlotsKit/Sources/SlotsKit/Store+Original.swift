import CoreGraphics
import Foundation

extension Store {
    /// One QR read held in memory, tied to the `original` file it came from.
    struct QRRead: Sendable {
        let original: String
        let payloads: [QRPayload]
    }

    /// The Shot's original, downsampled so its longest side is `maxPixelSize`.
    ///
    /// It is not `flattened.png`: the Markup is not drawn into this image, so a mark stays editable
    /// over the capture it was drawn on (ADR 0003).
    public func originalImage(for id: Shot.ID, maxPixelSize: Int) async throws -> CGImage {
        guard let shot = shots[id] else { throw RenderError.unknownShot(id) }
        return try await decodedOriginal(of: shot, id: id, maxPixelSize: maxPixelSize) { $0 }
    }

    /// The QR codes in the Shot's own image, decoded and read as they are found.
    ///
    /// One call for every surface that offers them, so the file read, the decode and Vision happen
    /// off the main actor here and not in each caller. What it reads is remembered until the Shot's
    /// image changes, so the editor and the palette do not read the same capture twice.
    public func qrPayloads(for id: Shot.ID) async throws -> [QRPayload] {
        guard let shot = shots[id] else { throw RenderError.unknownShot(id) }
        if let read = qrReads[id], read.original == shot.original { return read.payloads }
        let payloads = try await decodedOriginal(
            of: shot,
            id: id,
            maxPixelSize: capturedPixels(of: shot)
        ) {
            QRReader.payloads(in: $0)
        }
        // A Re-capture may have landed while the read ran: only the image it read is remembered.
        if shots[id]?.original == shot.original {
            qrReads[id] = QRRead(original: shot.original, payloads: payloads)
        }
        return payloads
    }

    private func capturedPixels(of shot: Shot) -> Int {
        Int(max(shot.pixelSize.width, shot.pixelSize.height).rounded())
    }

    /// Reads and decodes the Shot's `original.png` off the main actor, and hands the image to `work`
    /// there: a 6K capture takes over half a second to decode, so none of it may run on the main one.
    private func decodedOriginal<T: Sendable>(
        of shot: Shot,
        id: Shot.ID,
        maxPixelSize: Int,
        _ work: @escaping @Sendable (CGImage) -> T
    ) async throws -> T {
        let url = storage.shotDirectory(id).appending(path: shot.original)
        return try await Task.detached(priority: .userInitiated) {
            let data: Data
            do {
                data = try Data(contentsOf: url)
            } catch {
                throw RenderError.cannotRender(id)
            }
            guard let image = Renderer.downsample(data, maxPixelSize: maxPixelSize) else {
                throw RenderError.cannotRender(id)
            }
            return work(image)
        }.value
    }
}
