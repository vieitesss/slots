import AppKit
import SwiftUI

/// What Capture draws instead of a capture when Screen Recording is off: a glass
/// panel on the pointer's screen, and a surface on every other screen that closes it.
///
/// The panel is centred, so it stays where the user looks while the pointer is over
/// the app they meant to capture. A click anywhere but the panel closes it, which is
/// what the transparent catcher under the card is for.
struct MissingScreenRecordingPanel: View {
    let session: CaptureSession
    let screen: NSScreen
    /// Whether this is the pointer's screen, the one the card draws on.
    let isCentred: Bool

    var body: some View {
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { session.dismissMissingScreenRecording() }
            if isCentred {
                card
            }
        }
        .frame(width: screen.frame.width, height: screen.frame.height)
    }

    private var card: some View {
        VStack(spacing: 10) {
            Text("Slots can't see your screen")
                .font(.system(size: 13, weight: .semibold))
            Text("Turn on Screen Recording to capture. Your saved Shots still work.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Button("Not now") { session.dismissMissingScreenRecording() }
                Button("Allow…") { session.allowScreenRecording() }
                    .fontWeight(.semibold)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .padding(.top, 2)
        }
        .padding(16)
        .frame(width: 300)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        // The card is a click target of its own, so a click on it is not a click
        // outside it: the shape alone does not stop the catcher underneath.
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture {}
    }
}
