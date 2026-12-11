import SwiftUI

/// Shows a Slot's name above its chip once the pointer rests on the chip, and names the chip
/// "File into <name>" for VoiceOver.
///
/// The hint takes no part in the row's layout: the chip keeps its number and its size, the hint is
/// drawn over the stage above the chip's leading edge, and it takes no hits, so the pointer keeps
/// talking to the chip underneath. It appears far sooner than the system's `.help` tooltip, and
/// leaves at once so a stale name never sits under the pointer.
struct SlotNameHint: ViewModifier {
    let name: String
    /// False for a chip that shows the whole name already, where the hint would repeat it.
    let showsHint: Bool

    @State private var isHinted = false
    @State private var rest: Task<Void, Never>?

    /// Long enough that crossing a chip does not flash its name, short enough to feel immediate.
    private static let restDelay: Duration = .milliseconds(300)
    private static let maximumWidth: CGFloat = 220
    /// Read from the alignment guide, whose closure runs off the main actor.
    private nonisolated static let gap: CGFloat = 6

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topLeading) {
                if isHinted {
                    hint
                }
            }
            .onHover { resting in settle(resting) }
            .onDisappear { rest?.cancel() }
            .accessibilityLabel("File into \(name)")
    }

    /// Holds a small name up to a sensible width, and ellipsises the tail of one that is longer.
    private var hint: some View {
        Text(name)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            // A chip proposes its own small width to its overlay; `fixedSize` is what lets the
            // hint take the width it needs, up to `maximumWidth`, where the text truncates.
            .frame(maxWidth: Self.maximumWidth, alignment: .leading)
            .fixedSize()
            .alignmentGuide(.top) { $0[.bottom] + Self.gap }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func settle(_ resting: Bool) {
        rest?.cancel()
        rest = nil
        guard resting, showsHint else {
            isHinted = false
            return
        }
        rest = Task { @MainActor in
            try? await Task.sleep(for: Self.restDelay)
            guard !Task.isCancelled else { return }
            isHinted = true
        }
    }
}

extension View {
    /// Makes a Slot's chip name itself "File into <name>" for VoiceOver and show that name above
    /// itself once the pointer rests on it.
    func slotNameHint(_ name: String, showsHint: Bool = true) -> some View {
        modifier(SlotNameHint(name: name, showsHint: showsHint))
    }
}
