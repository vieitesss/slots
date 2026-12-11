import AppKit
import SlotsKit

/// The one way a QR code's payload is used: a link opens in the default browser, text goes to the
/// pasteboard under the copy pill. The Preview, the editor and the palette all call this.
@MainActor
enum QRAction {
    static func perform(_ payload: QRPayload, store: Store, stage: Stage, on screen: NSScreen?) {
        switch payload {
        case .link(let url):
            NSWorkspace.shared.open(url)
        case .text(let text):
            store.copyText(text)
            stage.showCopyNotice(CopyTarget.qr.notice(didCopy: true), on: screen)
        }
    }
}
