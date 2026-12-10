import AppKit
import SlotsKit
import SwiftUI

struct CropOverlay: View {
    let editor: Editor

    private static let bracketLength: CGFloat = 16
    private static let bracketWidth: CGFloat = 2
    private static let outlineWidth: CGFloat = 1
    private static let outsideOpacity: CGFloat = 0.4
    private static let haloWidth: CGFloat = 2
    private static let room: CGFloat = EditorLayout.cropHandleRoom

    var body: some View {
        let box = editor.cropBoxRect
        ZStack {
            if let box {
                Canvas { context, size in
                    draw(box, in: context, size: size)
                }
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

    private static let corners: [CropBox.Grip] = [.topLeft, .topRight, .bottomRight, .bottomLeft]

    private func bracket(_ grip: CropBox.Grip, of box: CGRect) -> Path {
        let corner = CGPoint(
            x: grip.isLeft ? box.minX : box.maxX,
            y: grip.isTop ? box.minY : box.maxY
        )
        let length = min(Self.bracketLength, min(box.width, box.height) / 2)
        let across = grip.isLeft ? length : -length
        let down = grip.isTop ? length : -length
        var path = Path()
        path.move(to: CGPoint(x: corner.x + across, y: corner.y))
        path.addLine(to: corner)
        path.addLine(to: CGPoint(x: corner.x, y: corner.y + down))
        return path
    }

    private func stroke(_ path: Path, width: CGFloat, in context: GraphicsContext) {
        context.stroke(
            path,
            with: .color(.black.opacity(0.35)),
            lineWidth: width + Self.haloWidth
        )
        context.stroke(path, with: .color(.white), lineWidth: width)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                editor.dragCrop(to: imagePoint(value.location))
            }
            .onEnded { _ in
                editor.endCropDrag()
            }
    }

    private func imagePoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - Self.room, y: point.y - Self.room)
    }
}
