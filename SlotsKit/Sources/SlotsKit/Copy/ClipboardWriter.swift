import AppKit
import Foundation

/// Writes a Copy to a pasteboard: one item per file, each a file URL and its PNG bytes.
///
/// Image copies carry no text: a paste target that takes both would show the Comment twice.
struct ClipboardWriter {
    /// One file of a Copy: where it was written, and the PNG bytes it holds.
    struct File: Sendable {
        let url: URL
        let png: Data
    }

    let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    /// One item per file: `public.file-url` to the temp PNG, and the same PNG as `public.png`.
    @discardableResult
    func write(files: [File]) -> Bool {
        pasteboard.clearContents()
        guard !files.isEmpty else { return true }
        return pasteboard.writeObjects(files.map(Self.item(for:)))
    }

    /// The plain text, and nothing else.
    @discardableResult
    func write(text: String) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    /// The folders the file URLs on the pasteboard live in, so no Copy deletes them.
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
