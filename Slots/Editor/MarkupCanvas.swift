import AppKit
import SlotsKit
import SwiftUI

struct MarkupCanvas: View {
    let editor: Editor

    private static let outlineInset: CGFloat = 3
    private static let handleSize: CGFloat = 7

    var body: some View {
        let scene = Scene(
            image: editor.image,
            imagePoints: editor.imagePoints,
            shotPoints: editor.shotPoints,
            crop: editor.canvasCrop,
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

    private struct Scene {
        let image: CGImage?
        let imagePoints: CGSize
        let shotPoints: CGSize
        let crop: CGRect?
        let markup: Markup
        let draft: Mark?
        let selected: Mark?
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

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                editor.dragMark(to: value.location, shift: NSEvent.modifierFlags.contains(.shift))
            }
            .onEnded { _ in
                editor.endMark()
            }
    }
}
