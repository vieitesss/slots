import SlotsKit
import SwiftUI

/// The pill a copy leaves at the bottom of the screen it came from: a symbol and one short
/// line saying whether it landed (spec 24, Copy).
///
/// It is drawn on the stage but is no surface's content: the surface that copied usually goes
/// as the copy lands. It takes neither mouse nor keys, and it holds still: the stage fades it
/// in and out, so nothing here animates.
struct CopyPill: View {
    let notice: CopyNotice

    /// How far the pill sits above the screen's bottom edge.
    static let bottomInset: CGFloat = 72

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: notice.didCopy ? "checkmark" : "exclamationmark.triangle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(notice.text)
                .font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .glassEffect(.regular, in: Capsule())
        .padding(.bottom, Self.bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}
