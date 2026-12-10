import AppKit
import Foundation

struct ClipboardWriter {
    struct File: Sendable {
        let url: URL
        let png: Data
    }

    let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    @discardableResult
    func write(files: [File]) -> Bool {
        pasteboard.clearContents()
        guard !files.isEmpty else { return true }
        return pasteboard.writeObjects(files.map(Self.item(for:)))
    }

    @discardableResult
    func write(text: String) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    func copiedFolders() -> Set<URL> {
        var folders: Set<URL> = []
        for item in pasteboard.pasteboardItems ?? [] {
            guard let string = item.string(forType: .fileURL),
                  let url = URL(string: string)
            else { continue }
            folders.insert(url.deletingLastPathComponent().standardizedFileURL)
        }
        return folders
    }

    private static func item(for file: File) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(file.url.absoluteString, forType: .fileURL)
        item.setData(file.png, forType: .png)
        return item
    }
}
