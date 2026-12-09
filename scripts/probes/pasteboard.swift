// Prints what the general pasteboard holds: each item's types, file name, and pixel sizes.
// Run after a Copy to see what an agent chat would receive.
// Run: swift scripts/probes/pasteboard.swift
import AppKit

func pixels(_ data: Data?) -> String {
    guard let data, let rep = NSBitmapImageRep(data: data) else { return "nil" }
    return "\(rep.pixelsWide)x\(rep.pixelsHigh)"
}

let items = NSPasteboard.general.pasteboardItems ?? []
print("itemCount=\(items.count)")
for (i, item) in items.enumerated() {
    var fileName = "nil"
    var urlPx = "nil"
    if let s = item.string(forType: .fileURL), let url = URL(string: s) {
        fileName = url.lastPathComponent
        urlPx = pixels(try? Data(contentsOf: url))
    }
    let text = item.string(forType: .string).map { String($0.prefix(60)) } ?? "nil"
    print("[\(i)] types=\(item.types.map(\.rawValue)) fileName=\(fileName) urlPx=\(urlPx)"
        + " pngPx=\(pixels(item.data(forType: .png))) text=\(text)")
}
