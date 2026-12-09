import AppKit
import SlotsKit
import SwiftUI

/// The Shot and its Markup in one Canvas: the capture upright, the Shot's marks drawn over it by
/// `MarkupDrawing`, the mark being dragged, and the selected mark's outline and handles
/// (ADR 0005, spec 24, Markup).
///
/// The drawing code runs in image points, the way `Renderer` flattens the same Shot, so a mark
/// looks here exactly as it does in the copied image and a Loupe magnifies the capture under it.
struct MarkupCanvas: View {
    let editor: Editor

    /// How far the selected mark's outline sits outside it, in points.
    private static let outlineInset: CGFloat = 3
    /// How big a handle is drawn, in points: big enough to hit, small enough not to cover the mark.
    private static let handleSize: CGFloat = 7

    var body: some View {
        // Read here, where the sheet follows the Shot: a mark added, undone, moved, or being
        // dragged redraws the Canvas, which draws what it was given rather than reading the editor.
        let scene = Scene(
            image: editor.image,
            imagePoints: editor.imagePoints,
            shotPoints: editor.shotPoints,
            crop: editor.shot?.crop,
            markup: editor.shownMarkup,
            draft: editor.draftMark,
            selected: editor.phase == .editing ? editor.shownSelectedMark : nil,
            showsHandles: editor.showsHandles
        )
        Canvas { context, size in
            draw(scene, in: context, size: size)
        }
        .contentShape(Rectangle())
        .gesture(drag)
    }

    /// What the Canvas draws: the capture, its marks, the drag in progress, and the selection.
    private struct Scene {
        let image: CGImage?
        /// The whole capture's size in image points, which the drawing code measures in.
        let imagePoints: CGSize
        /// The cropped part's size, which is what the sheet draws.
        let shotPoints: CGSize
        let crop: CGRect?
        let markup: Markup
        let draft: Mark?
        /// The selected mark: the one being moved, or the Shot's own.
        let selected: Mark?
        /// Whether the selected mark shows the handles that resize it.
        let showsHandles: Bool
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

        guard let selected = scene.selected,
              let bounds = MarkupDraft.bounds(of: selected.kind),
              let rect = MarkupDraft.viewRect(
                  bounds,
                  viewSize: size,
                  crop: scene.crop,
                  shotPoints: scene.shotPoints
              )
        else { return }
        context.stroke(
            Path(roundedRect: rect.insetBy(dx: -Self.outlineInset, dy: -Self.outlineInset), cornerRadius: 3),
            with: .color(.accentColor),
            lineWidth: 1.5
        )
        guard scene.showsHandles else { return }
        for handle in MarkupEditing.handles(of: selected.kind) {
            guard let point = MarkupDraft.viewPoint(
                handle.point,
                viewSize: size,
                crop: scene.crop,
                shotPoints: scene.shotPoints
            ) else { continue }
            drawHandle(handle.grip, at: point, in: context)
        }
    }

    /// One handle: a square on a box, and a round one at the end of a line or arrow.
    private func drawHandle(_ grip: MarkupEditing.Grip, at point: CGPoint, in context: GraphicsContext) {
        let box = CGRect(
            x: point.x - Self.handleSize / 2,
            y: point.y - Self.handleSize / 2,
            width: Self.handleSize,
            height: Self.handleSize
        )
        let path = grip.isEnd
            ? Path(ellipseIn: box)
            : Path(roundedRect: box, cornerRadius: 1.5)
        context.fill(path, with: .color(.white))
        context.stroke(path, with: .color(.accentColor), lineWidth: 1)
    }

    /// A drag over the Shot draws the mark its tool draws, and with Select picks a mark, moves it,
    /// or resizes it by a handle; a click on empty image deselects (spec 24, stories 46-57).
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
