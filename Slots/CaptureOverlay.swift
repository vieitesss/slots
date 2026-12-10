import AppKit
import SlotsKit
import SwiftUI

/// One screen's capture overlay: the guides that run from the pointer, the `+` that
/// replaces the cursor, and the region or window a click would take.
struct CaptureOverlay: View {
    let screen: NSScreen
    let session: CaptureSession

    var body: some View {
        ZStack {
            drawing
            CaptureInput(
                onMove: { session.pointerMoved(to: $0) },
                onPress: { session.pressed(at: $0) },
                onDrag: { session.dragged(to: $0) },
                onRelease: { session.released(at: $0) }
            )
        }
        .frame(width: screen.frame.width, height: screen.frame.height)
    }

    @ViewBuilder
    private var drawing: some View {
        ZStack(alignment: .topLeading) {
            if let selection = session.selection {
                outside(selection)
                border(selection)
            }
            if let window = session.highlightedWindow {
                Rectangle()
                    .path(in: local(window))
                    .fill(Color.white.opacity(0.15))
                Rectangle()
                    .path(in: local(window))
                    .stroke(Color.white, lineWidth: 2)
            }
            if let pointer = pointerOnScreen {
                guides(from: pointer)
                crosshair(at: pointer)
            }
        }
        .allowsHitTesting(false)
    }

    /// Everything but the selection, dimmed hard enough that the region reads as the part that
    /// stays on dark content too.
    private func outside(_ selection: NSRect) -> some View {
        Path { path in
            path.addRect(CGRect(origin: .zero, size: screen.frame.size))
            path.addRect(local(selection))
        }
        .fill(Color.black.opacity(0.45), style: FillStyle(eoFill: true))
    }

    /// The selection's edge, in the guides' two-tone style.
    private func border(_ selection: NSRect) -> some View {
        twoTone(Rectangle().path(in: local(selection)))
    }

    /// The guides from the pointer: the pointer's row and column, in the same two-tone style as
    /// the selection's edge.
    private func guides(from point: CGPoint) -> some View {
        twoTone(Path { path in
            path.move(to: CGPoint(x: 0, y: point.y))
            path.addLine(to: CGPoint(x: screen.frame.width, y: point.y))
            path.move(to: CGPoint(x: point.x, y: 0))
            path.addLine(to: CGPoint(x: point.x, y: screen.frame.height))
        })
    }

    /// An edge as white `[6, 4]` dashes over a solid black line, both one device pixel wide, so
    /// it reads on dark and on light content alike: the gaps between the dashes show the black
    /// line, and the edge reads as alternating white and black dashes.
    private func twoTone<S: Shape>(_ edge: S) -> some View {
        let width = 1 / screen.backingScaleFactor
        return ZStack {
            edge.stroke(Color.black, lineWidth: width)
            edge.stroke(Color.white, style: StrokeStyle(lineWidth: width, dash: [6, 4]))
        }
    }

    /// A solid black `+` three device pixels wide with a faint white edge, its arms
    /// nine points long, centred on the same pixel the guides cross at.
    private func crosshair(at point: CGPoint) -> some View {
        let width = 3 / screen.backingScaleFactor
        return ZStack {
            arms(at: point)
                .stroke(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: width + 2 / screen.backingScaleFactor))
            arms(at: point)
                .stroke(Color.black, style: StrokeStyle(lineWidth: width))
        }
    }

    private func arms(at point: CGPoint) -> Path {
        let arm: CGFloat = 9
        return Path { path in
            path.move(to: CGPoint(x: point.x - arm, y: point.y))
            path.addLine(to: CGPoint(x: point.x + arm, y: point.y))
            path.move(to: CGPoint(x: point.x, y: point.y - arm))
            path.addLine(to: CGPoint(x: point.x, y: point.y + arm))
        }
    }

    /// The pointer, snapped to the centre of a device pixel of this screen, in this view's
    /// coordinates, which measure y down from the screen's top, as the pixel grid does: the same
    /// rule serves both axes. Nil while the pointer is on another display.
    private var pointerOnScreen: CGPoint? {
        guard let pointer = session.pointer, screen.frame.contains(pointer) else { return nil }
        let scale = screen.backingScaleFactor
        let local = local(pointer)
        return CGPoint(
            x: PixelGrid.centre(of: local.x, scale: scale),
            y: PixelGrid.centre(of: local.y, scale: scale)
        )
    }

    /// AppKit's global screen space, which measures y up from the bottom of the
    /// main display, to this view's, which measures y down from the screen's top.
    private func local(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - screen.frame.minX, y: screen.frame.maxY - point.y)
    }

    private func local(_ rect: NSRect) -> CGRect {
        CGRect(origin: local(CGPoint(x: rect.minX, y: rect.maxY)), size: rect.size)
    }
}

/// Mouse input for one display's overlay.
///
/// A tracking area, not the window, is what delivers moves to a stage that is not
/// key, and only the pointer's stage is key: the session makes it key as the
/// pointer arrives.
private struct CaptureInput: NSViewRepresentable {
    let onMove: (CGPoint) -> Void
    let onPress: (CGPoint) -> Void
    let onDrag: (CGPoint) -> Void
    let onRelease: (CGPoint) -> Void

    func makeNSView(context: Context) -> InputView {
        let view = InputView()
        configure(view)
        return view
    }

    func updateNSView(_ view: InputView, context: Context) {
        configure(view)
    }

    private func configure(_ view: InputView) {
        view.onMove = onMove
        view.onPress = onPress
        view.onDrag = onDrag
        view.onRelease = onRelease
    }

    final class InputView: NSView {
        var onMove: ((CGPoint) -> Void)?
        var onPress: ((CGPoint) -> Void)?
        var onDrag: ((CGPoint) -> Void)?
        var onRelease: ((CGPoint) -> Void)?

        override var intrinsicContentSize: NSSize {
            NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            for area in trackingAreas {
                removeTrackingArea(area)
            }
            addTrackingArea(NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                owner: self
            ))
        }

        override func mouseMoved(with event: NSEvent) { onMove?(screenPoint(of: event)) }
        override func mouseEntered(with event: NSEvent) { onMove?(screenPoint(of: event)) }
        override func mouseDown(with event: NSEvent) { onPress?(screenPoint(of: event)) }
        override func mouseDragged(with event: NSEvent) { onDrag?(screenPoint(of: event)) }
        override func mouseUp(with event: NSEvent) { onRelease?(screenPoint(of: event)) }

        /// AppKit's global screen space, which is where the session keeps everything.
        private func screenPoint(of event: NSEvent) -> CGPoint {
            window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
        }
    }
}
