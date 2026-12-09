import AppKit
import SwiftUI

/// The grant bar's content: the app icon the user drags into System Settings, the
/// state's copy, and the `×` that closes it.
struct GrantBar: View {
    let flow: GrantFlow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 4) {
                icon
                Spacer(minLength: 0)
                close
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(flow.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(flow.state == .notShowingUp ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.primary))
                if let subtitle = flow.subtitle {
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: GrantFlow.width)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        // A tooltip for the drag, which is the whole point of the bar.
        .help("Drag Slots into the list")
    }

    /// The app icon, and the drag that carries the app itself.
    private var icon: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .frame(width: 40, height: 40)
            .onDrag {
                flow.dragged()
                return flow.dragItem
            }
            .help("Drag Slots into the list")
    }

    /// The `×` closes the bar at any time, whatever state it is in.
    private var close: some View {
        Button { flow.close() } label: {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 14, height: 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Close")
    }
}
