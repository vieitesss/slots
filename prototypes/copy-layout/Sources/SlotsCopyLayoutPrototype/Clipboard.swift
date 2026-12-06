// PROTOTYPE: throwaway. Writes the real clipboard layout from issue #6:
// one item per output file, each holding a file URL to a temp PNG and the same PNG as data.
// Image copies carry no text.
import AppKit

enum Clipboard {
  static let root = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: "Library/Caches/slots-copy-layout-prototype/Copies")

  static func slug(_ s: String) -> String {
    let parts = s.lowercased().split { !($0.isLetter || $0.isNumber) }
    return parts.isEmpty ? "slot" : parts.joined(separator: "-")
  }

  @discardableResult
  static func writeImages(_ outputs: [Output]) -> URL {
    let dir = root.appending(path: UUID().uuidString.lowercased())
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let items = outputs.map { out -> NSPasteboardItem in
      let png = Render.png(out.image)
      let url = dir.appending(path: out.fileName)
      try! png.write(to: url)
      let item = NSPasteboardItem()
      item.setString(url.absoluteString, forType: .fileURL)
      item.setData(png, forType: .png)
      return item
    }
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.writeObjects(items)
    return dir
  }

  static func writeText(_ text: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
  }

  /// What is on the general pasteboard right now, item by item.
  static func describe() -> String {
    let pb = NSPasteboard.general
    guard let items = pb.pasteboardItems, !items.isEmpty else { return "(empty)" }
    var lines = ["\(items.count) item(s), changeCount \(pb.changeCount)"]
    for (i, it) in items.enumerated() {
      lines.append("item \(i + 1): " + it.types.map(\.rawValue).joined(separator: ", "))
      if let s = it.string(forType: .fileURL), let u = URL(string: s) {
        lines.append("  file: \(u.path)")
      }
      if let d = it.data(forType: .png), let rep = NSBitmapImageRep(data: d) {
        lines.append("  png: \(rep.pixelsWide)×\(rep.pixelsHigh) px, \(ByteCountFormatter.string(fromByteCount: Int64(d.count), countStyle: .file))")
      }
      if let s = it.string(forType: .string) {
        let preview = s.count > 400 ? String(s.prefix(400)) + "…" : s
        lines.append("  text (\(s.count) chars):\n" + preview.split(separator: "\n", omittingEmptySubsequences: false).map { "    " + $0 }.joined(separator: "\n"))
      }
    }
    return lines.joined(separator: "\n")
  }
}
