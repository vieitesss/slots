import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Anything that stops a Shot being flattened into an image.
public enum RenderError: Error, Equatable {
    /// The Store holds no Shot with that id.
    case unknownShot(Shot.ID)
    /// The capture could not be read, drawn, or written out.
    case cannotRender(Shot.ID)
}

/// Draws a Shot and its PNG cache bytes (ADR 0005).
enum Renderer {
    /// The Shot at captured pixel resolution: the capture, its Markup, and its crop.
    ///
    /// The capture is drawn in image points from the top left, so the bitmap is flipped once and
    /// images and text are drawn back upright where they need it. Markup outside the crop falls
    /// outside the bitmap and is simply hidden, never deleted.
    static func render(_ shot: Shot, original: CGImage, band: CommentBand? = nil) -> CGImage? {
        let scale = shot.scale > 0 ? shot.scale : 1
        let imageSize = CGSize(width: shot.pixelSize.width / scale, height: shot.pixelSize.height / scale)
        let bounds = CGRect(origin: .zero, size: imageSize)
        // A crop is only ever as big as the capture: markup outside it is hidden, and a crop with
        // no capture inside it has nothing to draw.
        let crop = (shot.crop ?? bounds).intersection(bounds)
        guard let width = pixelSpan(crop.width, scale: scale),
              let height = pixelSpan(crop.height, scale: scale),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }

        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -crop.minX, y: -(crop.minY + crop.height))
        context.interpolationQuality = .high

        drawUpright(original, in: context, size: imageSize)
        shot.markup.draw(in: context, magnifying: original, imageSize: imageSize)
        guard let image = context.makeImage() else { return nil }
        // A Comment band is copy time only: drawn below the image, never cached.
        guard let band, band.hasContent else { return image }
        return band.drawn(below: image)
    }

    /// The bitmap size of a span of points, or nil when it is not a usable one.
    ///
    /// `shot.json` can carry any number, so the pixel count is bounded rather than trusted: a
    /// capture that is not a bitmap in the first place is `cannotRender`, never a trap.
    private static func pixelSpan(_ points: CGFloat, scale: CGFloat) -> Int? {
        let pixels = (points * scale).rounded()
        guard pixels.isFinite, pixels >= 1, pixels <= maxPixelSpan else { return nil }
        return Int(pixels)
    }

    /// Far beyond any screen's capture, so a hostile `pixelSize` fails instead of trapping.
    private static let maxPixelSpan: CGFloat = 65_536

    static func pngData(_ image: CGImage) -> Data? {
        guard let data = CFDataCreateMutable(nil, 0),
              let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    static func image(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// A thumbnail for the palette: `flattened.png` downsampled with ImageIO, with no file written.
    static func downsample(_ data: Data, maxPixelSize: Int) -> CGImage? {
        guard maxPixelSize > 0,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
