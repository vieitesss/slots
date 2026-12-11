import AppKit
import SlotsKit
import SwiftUI

/// Shows a Slot's name beside its chip once the pointer rests on the chip, and names the chip
/// "File into <name>" for VoiceOver.
///
/// The name draws in a panel of its own, placed in screen coordinates, so it hangs below a chip
/// that sits at the bottom edge of the window holding it and covers none of the chips beside it.
/// The panel takes no click and can never become key, so the palette, the Preview and the editor
/// keep the pointer, the keyboard and the focus. The name appears far sooner than the system's
/// `.help` tooltip, and leaves at once so a stale name never sits under the pointer.
struct SlotNameHint: ViewModifier {
    let text: String
    /// False for a chip that shows the whole name already, where the hint would repeat it.
    let showsHint: Bool
    let placement: SlotHintPlacement

    @State private var panel = SlotHintPanel()
    @State private var rest: Task<Void, Never>?

    /// Long enough that crossing a chip does not flash its name, short enough to feel immediate.
    private static let restDelay: Duration = .milliseconds(300)

    func body(content: Content) -> some View {
        content
            .background(ChipScreenRect { panel.anchor($0) })
            .onHover { settle($0) }
            .onDisappear {
                rest?.cancel()
                rest = nil
                panel.release()
            }
    }

    private func settle(_ resting: Bool) {
        rest?.cancel()
        rest = nil
        guard resting, showsHint else {
            panel.hide()
            return
        }
        rest = Task { @MainActor in
            try? await Task.sleep(for: Self.restDelay)
            guard !Task.isCancelled else { return }
            panel.show(text, placement: placement)
        }
    }
}

extension View {
    /// Makes a Slot's chip name itself "File into <name>" for VoiceOver and show that name beside
    /// itself once the pointer rests on it.
    func slotNameHint(
        _ name: String,
        showsHint: Bool = true,
        placement: SlotHintPlacement = .above
    ) -> some View {
        modifier(SlotNameHint(text: name, showsHint: showsHint, placement: placement))
            .accessibilityLabel("File into \(name)")
    }

    /// The fast stand-in for the system's `.help`: shows `text` beside the chip once the pointer
    /// rests on it, and keeps `text` as what VoiceOver reads for the chip.
    func slotHelp(_ text: String, placement: SlotHintPlacement = .above) -> some View {
        modifier(SlotNameHint(text: text, showsHint: true, placement: placement))
            .accessibilityHint(text)
    }
}

/// A Slot's name in the glass callout the hint's panel draws, the same on every surface so a chip's
/// name reads the same in the palette, over a Preview and in the editor.
private struct SlotNameHintCallout: View {
    let text: String
    let placement: SlotHintPlacement

    private static let maximumWidth: CGFloat = 220
    private static let cornerRadius: CGFloat = 6
    /// A pointing callout's arrow: narrow enough to read as a pointer, tall enough that the box
    /// below it starts clear of the gap.
    private static let arrow = CGSize(width: 12, height: 10)

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .padding(.top, placement == .below ? Self.arrow.height : 0)
            .glassEffect(.regular, in: glass)
            // The panel proposes no width; `fixedSize` is what lets the callout take the width it
            // needs, up to `maximumWidth`, where the text truncates.
            .frame(maxWidth: Self.maximumWidth, alignment: .leading)
            .fixedSize()
            .accessibilityHidden(true)
    }

    private var glass: AnyShape {
        switch placement {
        case .above:
            AnyShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        case .below:
            AnyShape(PointingBox(arrow: Self.arrow, cornerRadius: Self.cornerRadius))
        }
    }

    /// A rounded box with an arrow rising from its top edge, so the callout reads as hanging from
    /// the chip above it rather than floating under it. The arrow sits in the callout's top
    /// padding, and starts clear of the box's leading corner so its base meets the straight edge.
    private struct PointingBox: Shape {
        let arrow: CGSize
        let cornerRadius: CGFloat

        func path(in rect: CGRect) -> Path {
            let top = rect.minY + arrow.height
            var path = Path(
                roundedRect: CGRect(
                    x: rect.minX,
                    y: top,
                    width: rect.width,
                    height: max(0, rect.height - arrow.height)
                ),
                cornerRadius: cornerRadius
            )
            let leading = rect.minX + cornerRadius + arrow.width / 2
            path.move(to: CGPoint(x: leading - arrow.width / 2, y: top))
            path.addLine(to: CGPoint(x: leading, y: rect.minY))
            path.addLine(to: CGPoint(x: leading + arrow.width / 2, y: top))
            path.closeSubpath()
            return path
        }
    }
}

/// The borderless panel that draws one chip's name: it sits where the chip is on screen, outside
/// the window the chip is drawn in, and takes nothing from that window.
@MainActor
private final class SlotHintPanel {
    /// The view behind the chip, read for its rect when the name is shown: SwiftUI does not lay a
    /// view out again when it moves without resizing, so a rect cached at layout time goes stale.
    private weak var chip: ChipScreenRect.Reporter?
    private var panel: NSPanel?
    private var host: NSHostingView<AnyView>?

    func anchor(_ chip: ChipScreenRect.Reporter) {
        self.chip = chip
    }

    func show(_ text: String, placement: SlotHintPlacement) {
        guard let chip = chip?.screenRect else { return }
        let host = makeHost()
        host.rootView = AnyView(SlotNameHintCallout(text: text, placement: placement))
        let size = host.fittingSize
        guard let panel, size.width > 0, size.height > 0 else { return }
        host.frame = CGRect(origin: .zero, size: size)
        panel.setFrame(
            SlotHintLayout.frame(forChip: chip, hintSize: size, placement: placement),
            display: false
        )
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func release() {
        panel?.close()
        panel = nil
        host = nil
        chip = nil
    }

    private func makeHost() -> NSHostingView<AnyView> {
        if let host { return host }
        let panel = HintWindow(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.animationBehavior = .none
        // A step above the stage, so a surface that reorders its panels never buries the name.
        panel.level = NSWindow.Level(rawValue: Stage.level.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        panel.contentView = host
        self.panel = panel
        self.host = host
        return host
    }
}

private final class HintWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Sits behind the chip so the hint can ask it, when the hint shows, where the chip is on screen.
private struct ChipScreenRect: NSViewRepresentable {
    let adopt: (Reporter) -> Void

    func makeNSView(context: Context) -> Reporter {
        let view = Reporter()
        adopt(view)
        return view
    }

    func updateNSView(_ view: Reporter, context: Context) {}

    final class Reporter: NSView {
        /// In AppKit's screen space: the origin is the bottom-left corner of the main display and
        /// y grows up.
        var screenRect: CGRect? {
            guard let window else { return nil }
            return window.convertToScreen(convert(bounds, to: nil))
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
