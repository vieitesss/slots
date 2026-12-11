import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// QR codes composed onto a white canvas, so Vision has the quiet zone it needs.
enum QRFixtures {
    private static let context = CIContext()

    /// One QR code for `payload`, its modules `modulePixels` pixels wide.
    static func code(_ payload: String, modulePixels: CGFloat = 8) -> CIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        return filter.outputImage?.transformed(by: CGAffineTransform(scaleX: modulePixels, y: modulePixels))
    }

    /// A white `size` canvas with each code placed at `origin`, in Core Image coordinates.
    static func canvas(_ size: CGSize, _ codes: [(payload: String, origin: CGPoint)]) -> CGImage? {
        var canvas = CIImage(color: .white).cropped(to: CGRect(origin: .zero, size: size))
        for placement in codes {
            guard let image = code(placement.payload, modulePixels: 8) else { return nil }
            canvas = image
                .transformed(by: CGAffineTransform(translationX: placement.origin.x, y: placement.origin.y))
                .composited(over: canvas)
        }
        return context.createCGImage(canvas, from: canvas.extent)
    }
}
