import SlotsKit
import SwiftUI

struct CopyPill: View {
    let notice: CopyNotice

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
