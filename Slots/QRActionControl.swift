import SlotsKit
import SwiftUI

/// A Shot's QR codes as one control: a single code is a button that performs it, and several are a
/// menu that lists them. The caller builds the label, so the Preview's action row and the editor's
/// control row keep their own look; the titles, the help and the list come from `QRPayload`.
struct QRActionControl<Label: View>: View {
    let payloads: [QRPayload]
    let use: (QRPayload) -> Void
    /// The caller's look for the control, from the title and symbol it shows.
    @ViewBuilder let label: (String, String) -> Label

    @ViewBuilder var body: some View {
        if payloads.showsMenu, let title = payloads.actionTitle {
            Menu {
                ForEach(payloads, id: \.decoded) { payload in
                    Button(payload.decoded) { use(payload) }
                }
            } label: {
                label(title, "qrcode")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(QRPayload.menuHelp)
            .accessibilityLabel(title)
        } else if let payload = payloads.first {
            Button { use(payload) } label: { label(payload.title, payload.systemImage) }
                .help(payload.help)
                .accessibilityLabel(payload.title)
        }
    }
}
