import AppKit
import SlotsKit
import SwiftUI

struct PreviewCard: View {
    let preview: Preview
    let screen: NSScreen

    static let size = CGSize(width: 320, height: 256)
    static let imageSize = CGSize(width: 300, height: 189)
    static let margin: CGFloat = 16
    static let cornerRadius: CGFloat = 15
    static let shotCornerRadius: CGFloat = 10

    static let padding: CGFloat = 10
    private static let spacing: CGFloat = 8
    private static let countdownHeight: CGFloat = 3
    private static let actionsHeight: CGFloat = 28
    private static let drop: CGFloat = 40
    private static let discardScale: CGFloat = 0.8
    private static let iconCornerRadius: CGFloat = 7
    private static let iconSize = CGSize(width: 22, height: 22)

    static func topInset(on screen: NSScreen) -> CGFloat {
        screen.frame.maxY - screen.visibleFrame.maxY + margin
    }

    static func trailingInset(on screen: NSScreen) -> CGFloat {
        screen.frame.maxX - screen.visibleFrame.maxX + margin
    }

    var body: some View {
        ZStack {
            Color.clear
            glass
            shot
            panes
        }
        .frame(width: screen.frame.width, height: screen.frame.height)
    }

    private var glass: some View {
        Morph(progress: preview.morph, flight: glassFlight) { radius in
            Color.clear
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .contentShape(Rectangle())
        }
        .opacity(preview.glassOpacity)
        .onTapGesture { preview.openEditor() }
        // The action row sits above the glass as a sibling, so SwiftUI fires this hover exit
        // when the pointer moves onto it (issue #28).
        .onHover { isHovering in
            if !isHovering {
                preview.pollPointer()
            }
        }
    }

    private var shot: some View {
        Morph(progress: preview.morph, flight: shotFlight) { _ in
            image
        }
        .opacity(preview.shotOpacity)
    }

    private var image: some View {
        Group {
            if let captured = preview.image {
                Image(decorative: captured, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Rectangle().fill(Color.primary.opacity(0.08))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { preview.openEditor() }
        .onDrag { preview.dragOut() ?? NSItemProvider() }
        .help("Open the editor")
    }

    private var panes: some View {
        VStack(spacing: Self.spacing) {
            countdown
            actions
        }
        .frame(width: Self.imageSize.width, height: panesFrame.height)
        .position(x: panesFrame.midX, y: panesFrame.midY)
        .opacity(preview.panesOpacity)
    }

    private var countdown: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: proxy.size.width * preview.progress)
            }
        }
        .frame(height: Self.countdownHeight)
        .allowsHitTesting(false)
        .accessibilityLabel("Time left before the Shot is filed")
    }

    private var actions: some View {
        HStack(spacing: 6) {
            ForEach(1...Library.slotCount, id: \.self) { slot in
                slotButton(slot)
            }
            Spacer(minLength: 8)
            qrButton
            actionButton("Comment", systemImage: "text.bubble", help: "Comment on this Shot") {
                preview.openEditor(focusingComment: true)
            }
            actionButton("Copy", systemImage: "doc.on.doc", help: "Copy and file this Shot") {
                preview.copyAndFile()
            }
            actionButton("Discard", systemImage: "xmark", help: "Discard this Shot") {
                preview.discard()
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: .medium))
        .frame(height: Self.actionsHeight)
    }

    @ViewBuilder
    private var qrButton: some View {
        if preview.qr.count == 1, let payload = preview.qr.first {
            if QRReader.url(for: payload) != nil {
                actionButton("Open Link", systemImage: "link", help: "Open the link this Shot's QR code holds") {
                    preview.useQR(payload)
                }
            } else {
                actionButton("Copy QR", systemImage: "qrcode", help: "Copy the text this Shot's QR code holds") {
                    preview.useQR(payload)
                }
            }
        } else if preview.qr.count > 1 {
            Menu {
                ForEach(preview.qr, id: \.self) { payload in
                    Button(payload) { preview.useQR(payload) }
                }
            } label: {
                Image(systemName: "qrcode")
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .help("Open or copy a QR code in this Shot")
            .accessibilityLabel("QR")
        }
    }

    private func actionButton(
        _ title: String,
        systemImage: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .help(help)
        .accessibilityLabel(title)
    }

    private func slotButton(_ slot: Int) -> some View {
        let isCurrent = slot == preview.currentSlot
        return Button { preview.file(into: slot) } label: {
            Text("\(slot)")
                .foregroundStyle(isCurrent ? Color.white : Color.primary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(isCurrent ? Color.accentColor : Color.primary.opacity(0.1)))
        }
        .help("File into Slot \(slot)")
    }

    private var cardFrame: CGRect {
        CGRect(
            x: screen.frame.width - Self.trailingInset(on: screen) - Self.size.width,
            y: Self.topInset(on: screen),
            width: Self.size.width,
            height: Self.size.height
        )
    }

    private var imageFrame: CGRect {
        CGRect(
            x: cardFrame.minX + Self.padding,
            y: cardFrame.minY + Self.padding,
            width: Self.imageSize.width,
            height: Self.imageSize.height
        )
    }

    private var panesFrame: CGRect {
        CGRect(
            x: cardFrame.minX + Self.padding,
            y: imageFrame.maxY + Self.spacing,
            width: Self.imageSize.width,
            height: Self.countdownHeight + Self.spacing + Self.actionsHeight
        )
    }

    private var capturedFrame: CGRect {
        guard let origin = preview.origin else { return cardFrame }
        return local(origin.rect)
    }

    private var glassFlight: MorphFlight {
        switch preview.phase {
        case .arriving, .resting:
            MorphFlight(
                from: capturedFrame,
                to: cardFrame,
                fromRadius: 0,
                toRadius: Self.cornerRadius
            )
        case .filing:
            MorphFlight(
                from: cardFrame,
                to: iconFrame,
                fromRadius: Self.cornerRadius,
                toRadius: Self.iconCornerRadius
            )
        case .discarding:
            MorphFlight(
                from: cardFrame,
                to: Self.dropped(cardFrame),
                fromRadius: Self.cornerRadius,
                toRadius: Self.cornerRadius * Self.discardScale
            )
        }
    }

    private var shotFlight: MorphFlight {
        switch preview.phase {
        case .arriving, .resting:
            MorphFlight(
                from: capturedFrame,
                to: imageFrame,
                fromRadius: 0,
                toRadius: Self.shotCornerRadius
            )
        case .filing:
            MorphFlight(
                from: imageFrame,
                to: iconFrame,
                fromRadius: Self.shotCornerRadius,
                toRadius: Self.iconCornerRadius
            )
        case .discarding:
            MorphFlight(
                from: imageFrame,
                to: Self.dropped(imageFrame),
                fromRadius: Self.shotCornerRadius,
                toRadius: Self.shotCornerRadius * Self.discardScale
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
        guard let icon = preview.iconFrame?() else {
            return CGRect(
                x: screen.frame.width - Self.margin - Self.iconSize.width,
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
