import AppKit
import SlotsKit
import SwiftUI

/// The Shot and its Markup in one Canvas: the capture upright, the Shot's marks drawn over it by
/// `MarkupDrawing`, the mark being dragged, and the selected mark's outline (ADR 0005,
/// spec 24, Markup).
///
/// The drawing code runs in image points, the way `Renderer` flattens the same Shot, so a mark
/// looks here exactly as it does in the copied image and a Loupe magnifies the capture under it.
struct MarkupCanvas: View {
    let editor: Editor

    /// How far the selected mark's outline sits outside it, in points.
    private static let outlineInset: CGFloat = 3

    var body: some View {
        // Read here, where the sheet follows the Shot: a mark added, undone, or being dragged
        // redraws the Canvas, which draws what it was given rather than reading the editor.
        let scene = Scene(
            image: editor.image,
            imagePoints: editor.imagePoints,
            shotPoints: editor.shotPoints,
            crop: editor.shot?.crop,
            markup: editor.shot?.markup ?? Markup(),
            draft: editor.draftMark,
            outline: editor.phase == .editing ? selectedBounds : nil
        )
        Canvas { context, size in
            draw(scene, in: context, size: size)
        }
        .contentShape(Rectangle())
        .gesture(drag)
    }

    /// What the Canvas draws: the capture, its marks, the drag in progress, and the outline.
    private struct Scene {
        let image: CGImage?
        /// The whole capture's size in image points, which the drawing code measures in.
        let imagePoints: CGSize
        /// The cropped part's size, which is what the sheet draws.
        let shotPoints: CGSize
        let crop: CGRect?
        let markup: Markup
        let draft: Mark?
        /// The selected mark's bounds, in image points.
        let outline: CGRect?
    }

    /// The box a selected mark is outlined in, which only a mark that is still in the Markup has.
    private var selectedBounds: CGRect? {
        guard let mark = editor.selectedMarkValue else { return nil }
        return MarkupDraft.bounds(of: mark.kind)
    }

    private func draw(_ scene: Scene, in context: GraphicsContext, size: CGSize) {
        guard let image = scene.image,
              scene.shotPoints.width > 0, scene.shotPoints.height > 0
        else { return }
        let scaleX = size.width / scene.shotPoints.width
        let scaleY = size.height / scene.shotPoints.height
        let imagePoints = scene.imagePoints

        context.withCGContext { context in
            context.interpolationQuality = .high
            context.scaleBy(x: scaleX, y: scaleY)
            // A crop moves the capture under the view, so the marks outside it are hidden rather
            // than deleted (spec 24, story 65).
            if let crop = scene.crop {
                context.translateBy(x: -crop.minX, y: -crop.minY)
            }
            drawUpright(image, in: context, size: imagePoints)
            scene.markup.draw(in: context, magnifying: image, imageSize: imagePoints)
            if let draft = scene.draft {
                Markup(marks: [draft]).draw(in: context, magnifying: image, imageSize: imagePoints)
            }
        }

        guard let outline = scene.outline,
              let rect = viewRect(outline, in: size, crop: scene.crop, shotPoints: scene.shotPoints)
        else { return }
        context.stroke(
            Path(roundedRect: rect, cornerRadius: 3),
            with: .color(.accentColor),
            lineWidth: 1.5
        )
    }

    /// A rect in image points, in the canvas's own points, with the outline's room around it.
    private func viewRect(
        _ rect: CGRect,
        in size: CGSize,
        crop: CGRect?,
        shotPoints: CGSize
    ) -> CGRect? {
        let scaleX = size.width / shotPoints.width
        let scaleY = size.height / shotPoints.height
        let drawn = CGRect(
            x: (rect.minX - (crop?.minX ?? 0)) * scaleX,
            y: (rect.minY - (crop?.minY ?? 0)) * scaleY,
            width: rect.width * scaleX,
            height: rect.height * scaleY
        )
        return drawn.insetBy(dx: -Self.outlineInset, dy: -Self.outlineInset)
    }

    /// A drag over the Shot draws the mark its tool draws; a click with Select deselects
    /// (spec 24, stories 46-56).
    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                // Shift is the drawing constraint, and only AppKit knows it at this moment.
                editor.dragMark(to: value.location, shift: NSEvent.modifierFlags.contains(.shift))
            }
            .onEnded { _ in
                editor.endMark()
            }
    }
}
