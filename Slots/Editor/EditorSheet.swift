import AppKit
import SlotsKit
import SwiftUI

struct EditorSheet: View {
    let editor: Editor
    let screen: NSScreen

    private static let iconCornerRadius: CGFloat = 7
    private static let iconSize = CGSize(width: 22, height: 22)
    private static let drop: CGFloat = 40
    private static let discardScale: CGFloat = 0.8

    private var frames: EditorFrames { editor.frames }

    var body: some View {
        ZStack {
            Color.clear
            glass
            shot
            cropOverlay
            panes
        }
        .frame(width: screen.frame.width, height: screen.frame.height)
    }

    private var glass: some View {
        Morph(progress: editor.morph, flight: glassFlight) { radius in
            Color.clear
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .contentShape(Rectangle())
        }
        .opacity(editor.glassOpacity)
        .onTapGesture { editor.takeKeys() }
    }

    private var shot: some View {
        Morph(progress: editor.morph, flight: shotFlight) { _ in
            image
        }
        .opacity(editor.shotOpacity)
    }

    private var image: some View {
        ZStack {
            if editor.image == nil {
                Rectangle().fill(Color.primary.opacity(0.08))
            }
            MarkupCanvas(editor: editor)
            if let mark = editor.editingText {
                MarkupTextView(editor: editor, mark: mark)
            }
        }
    }

    @ViewBuilder private var cropOverlay: some View {
        if editor.isCropping {
            CropOverlay(editor: editor)
                .frame(width: frames.cropOverlay.width, height: frames.cropOverlay.height)
                .position(x: frames.cropOverlay.midX, y: frames.cropOverlay.midY)
                .opacity(editor.shotOpacity)
        }
    }

    private var panes: some View {
        ZStack {
            toolColumn
            commentField
            controlRow
            styleBar
        }
        .frame(width: screen.frame.width, height: screen.frame.height)
        .opacity(editor.panesOpacity)
        .allowsHitTesting(editor.phase == .editing)
    }

    private var toolColumn: some View {
        ToolColumn(editor: editor)
            .glassEffect(
                .regular,
                in: RoundedRectangle(
                    cornerRadius: EditorLayout.toolColumnCornerRadius,
                    style: .continuous
                )
            )
            .contentShape(Rectangle())
            .onTapGesture { editor.takeKeys() }
            .frame(width: frames.tools.width, height: frames.tools.height)
            .position(x: frames.tools.midX, y: frames.tools.midY)
    }

    private var commentField: some View {
        CommentField(editor: editor)
            .frame(width: frames.comment.width, height: frames.comment.height)
            .position(x: frames.comment.midX, y: frames.comment.midY)
    }

    private var controlRow: some View {
        ControlRow(editor: editor)
            .frame(width: frames.controls.width, height: frames.controls.height)
            .position(x: frames.controls.midX, y: frames.controls.midY)
    }

    @ViewBuilder private var styleBar: some View {
        if let frame = editor.styleBarFrame {
            MarkupStyleBar(editor: editor)
                .position(x: frame.midX, y: frame.midY)
        }
    }

    private var glassFlight: MorphFlight {
        switch editor.phase {
        case .opening, .editing:
            MorphFlight(
                from: editor.handover.card,
                to: frames.sheet,
                fromRadius: PreviewCard.cornerRadius,
                toRadius: EditorLayout.cornerRadius
            )
        case .filing:
            MorphFlight(
                from: frames.sheet,
                to: iconFrame,
                fromRadius: EditorLayout.cornerRadius,
                toRadius: Self.iconCornerRadius
            )
        case .discarding:
            MorphFlight(
                from: frames.sheet,
                to: Self.dropped(frames.sheet),
                fromRadius: EditorLayout.cornerRadius,
                toRadius: EditorLayout.cornerRadius * Self.discardScale
            )
        }
    }

    private var shotFlight: MorphFlight {
        switch editor.phase {
        case .opening, .editing:
            MorphFlight(
                from: editor.handover.shot,
                to: frames.shot,
                fromRadius: PreviewCard.shotCornerRadius,
                toRadius: EditorLayout.shotCornerRadius
            )
        case .filing:
            MorphFlight(
                from: frames.shot,
                to: iconFrame,
                fromRadius: EditorLayout.shotCornerRadius,
                toRadius: Self.iconCornerRadius
            )
        case .discarding:
            MorphFlight(
                from: frames.shot,
                to: Self.dropped(frames.shot),
                fromRadius: EditorLayout.shotCornerRadius,
                toRadius: EditorLayout.shotCornerRadius * Self.discardScale
            )
        }
    }

    private static func dropped(_ rect: CGRect) -> CGRect {
        CGRect(
            x: rect.midX - rect.width * discardScale / 2,
            y: rect.midY - rect.height * discardScale / 2 + drop,
            width: rect.width * discardScale,
            height: rect.height * discardScale
        )
    }

    private var iconFrame: CGRect {
        guard let icon = editor.iconFrame?() else {
            return CGRect(
                x: screen.frame.width - 16 - Self.iconSize.width,
                y: 0,
                width: Self.iconSize.width,
                height: Self.iconSize.height
            )
        }
        guard let iconScreen = NSScreen.screens.first(where: {
            $0.frame.contains(CGPoint(x: icon.midX, y: icon.midY))
        }), iconScreen.displayID != screen.displayID else {
            return local(icon)
        }
        return local(NSRect(
            x: screen.frame.maxX - (iconScreen.frame.maxX - icon.minX),
            y: screen.frame.maxY - (iconScreen.frame.maxY - icon.minY),
            width: icon.width,
            height: icon.height
        ))
    }

    private func local(_ rect: NSRect) -> CGRect {
        CGRect(
            x: rect.minX - screen.frame.minX,
            y: screen.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }
}
