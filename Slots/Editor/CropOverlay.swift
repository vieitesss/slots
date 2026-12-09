import AppKit
import SlotsKit
import SwiftUI

/// The crop box over the Shot while the Crop tool has the sheet: the box itself, the part of the
/// image it leaves out dimmed, and a bracket on each corner to say where it can be grabbed
/// (spec 24, stories 64-68).
///
/// It takes the drag and hands it to the editor in the canvas's own points; `CropBox` decides what
/// the drag takes hold of and where the box lands, so nothing here measures anything.
struct CropOverlay: View {
    let editor: Editor

    /// How long a corner's bracket is, and how thick the box and the brackets are, in points.
    private static let bracketLength: CGFloat = 16
    private static let bracketWidth: CGFloat = 2
    private static let outlineWidth: CGFloat = 1
    /// How solid the part of the image outside the box is, so the crop itself stands out.
    private static let outsideOpacity: CGFloat = 0.4
    /// The halo a line keeps, which is what shows it over a light image as well as a dark one.
    private static let haloWidth: CGFloat = 2
    /// The room the sheet keeps around the image, which the overlay takes the drag in as well as
    /// drawing in: the handles at the image's edge are grabbed out here (spec 24, story 66).
    private static let room: CGFloat = EditorLayout.cropHandleRoom

    var body: some View {
        // Read here, where the sheet follows the box: a drag redraws the Canvas with the new rect.
        let box = editor.cropBoxRect
        ZStack {
            if let box {
                Canvas { context, size in
                    draw(box, in: context, size: size)
                }
                // The Shot's own corners, so the part outside the box does not square them off.
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: EditorLayout.shotCornerRadius,
                        style: .continuous
                    )
                )
            }
        }
        .padding(Self.room)
        .contentShape(Rectangle())
        .gesture(drag)
    }

    // MARK: - Drawing

    private func draw(_ box: CGRect, in context: GraphicsContext, size: CGSize) {
        var outside = Path(CGRect(origin: .zero, size: size))
        outside.addRect(box)
        context.fill(
            outside,
            with: .color(.black.opacity(Self.outsideOpacity)),
            style: FillStyle(eoFill: true)
        )
        stroke(Path(box), width: Self.outlineWidth, in: context)
        for grip in Self.corners {
            stroke(bracket(grip, of: box), width: Self.bracketWidth, in: context)
        }
    }

    /// The four corners, which are the grips a bracket is drawn on.
    private static let corners: [CropBox.Grip] = [.topLeft, .topRight, .bottomRight, .bottomLeft]

    /// One corner's bracket: two arms along its edges, so the grip reads as a corner rather than a
    /// point (spec 24, story 67).
    private func bracket(_ grip: CropBox.Grip, of box: CGRect) -> Path {
        let corner = CGPoint(
            x: grip.isLeft ? box.minX : box.maxX,
            y: grip.isTop ? box.minY : box.maxY
        )
        // A small box keeps its brackets inside itself, so the two arms never cross.
        let length = min(Self.bracketLength, min(box.width, box.height) / 2)
        let across = grip.isLeft ? length : -length
        let down = grip.isTop ? length : -length
        var path = Path()
        path.move(to: CGPoint(x: corner.x + across, y: corner.y))
        path.addLine(to: corner)
        path.addLine(to: CGPoint(x: corner.x, y: corner.y + down))
        return path
    }

    /// A line that shows on any image: a dark halo with white over it.
    private func stroke(_ path: Path, width: CGFloat, in context: GraphicsContext) {
        context.stroke(
            path,
            with: .color(.black.opacity(0.35)),
            lineWidth: width + Self.haloWidth
        )
        context.stroke(path, with: .color(.white), lineWidth: width)
    }

    // MARK: - The drag

    /// The drag over the image and the room around it: a corner or an edge resizes the box, its
    /// inside moves it, and the rest of the image draws a new one (spec 24, story 67).
    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                editor.dragCrop(to: imagePoint(value.location))
            }
            .onEnded { _ in
                editor.endCropDrag()
            }
    }

    /// A press in the overlay's points in the canvas's own: the room is on every side of the
    /// image, so the press moves up and left by it.
    private func imagePoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - Self.room, y: point.y - Self.room)
    }
}
