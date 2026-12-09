import SwiftUI

/// One line of a Settings column: what it is, what it says, and the control that
/// changes it.
///
/// The welcome window shows the same rows, so a row holds no Settings state: the
/// title, an optional detail line, and the control are all it draws.
struct SettingsRow<Control: View>: View {
    let title: String
    /// The line under the title: the row's status, or why it can't change.
    let detail: String?
    let control: Control

    init(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12))
                if let detail {
                    Text(detail)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
    }
}
