import CoreGraphics
import Foundation
import Vision

/// Reads the QR codes in one image.
public enum QRReader {
    /// The payloads of the QR codes in `image`, in reading order: top to bottom, left to right,
    /// within a row. A code with an empty payload is dropped, and so is a repeat of one already
    /// listed. Anything that is not a QR code is not read.
    ///
    /// Vision decodes on the calling thread, so call this off the main one.
    public static func payloads(in image: CGImage) -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: image)
        // An image Vision cannot take has no codes in it, as far as a caller can act on.
        guard (try? handler.perform([request])) != nil else { return [] }

        let codes = (request.results ?? []).compactMap { observation -> Code? in
            guard let payload = observation.payloadStringValue, !payload.isEmpty else { return nil }
            return Code(payload: payload, box: observation.boundingBox)
        }
        var seen: Set<String> = []
        return readingOrder(codes).compactMap { seen.insert($0.payload).inserted ? $0.payload : nil }
    }

    /// The `http` or `https` address `payload` holds, or nil when it is text rather than a link.
    public static func url(for payload: String) -> URL? {
        guard let url = URL(string: payload),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else { return nil }
        return url
    }

    private struct Code {
        let payload: String
        let box: CGRect
    }

    /// Top to bottom, then left to right within a row. Two boxes share a row when they overlap
    /// vertically, so codes that sit at slightly different heights still read left to right.
    private static func readingOrder(_ codes: [Code]) -> [Code] {
        var rows: [[Code]] = []
        for code in codes.sorted(by: { $0.box.maxY > $1.box.maxY }) {
            if let row = rows.firstIndex(where: { stack in
                stack.contains { $0.box.minY < code.box.maxY && code.box.minY < $0.box.maxY }
            }) {
                rows[row].append(code)
            } else {
                rows.append([code])
            }
        }
        return rows.flatMap { $0.sorted { $0.box.minX < $1.box.minX } }
    }
}
