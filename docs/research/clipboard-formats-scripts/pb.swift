// Write a chosen pasteboard layout, then report what each reader strategy sees.
// Usage: swift pb.swift <case>
//   png            one item: public.png
//   tiff           one item: public.tiff only
//   png+text       one item: public.png + public.utf8-plain-text
//   text+png       one item: public.utf8-plain-text first, then public.png
//   png+html       one item: public.png + public.html (data: URI <img>) + text
//   two-png        two items, each public.png (+ per-item text)
//   files          two items, each public.file-url to a PNG on disk (+ text = path)
//   paths          one item: plain text, each Comment line followed by its Shot's escaped absolute path
//   nsimage        writeObjects([NSImage]) the way many apps do
//   readonly       do not write, just inspect the current pasteboard
import AppKit

let args = CommandLine.arguments
let mode = args.count > 1 ? args[1] : "readonly"
let pb = NSPasteboard.general

// A coloured square with a large label, so a pasted thumbnail shows which Shot arrived.
func makePNG(_ color: NSColor, _ size: Int, _ label: String) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    color.setFill()
    NSRect(x: 0, y: 0, width: size, height: size).fill()
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: CGFloat(size) / 5),
                                                .foregroundColor: NSColor.white]
    let text = NSAttributedString(string: label, attributes: attrs)
    let box = text.size()
    text.draw(at: NSPoint(x: (CGFloat(size) - box.width) / 2, y: (CGFloat(size) - box.height) / 2))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let red = makePNG(.red, 400, "SHOT 1")
let blue = makePNG(.blue, 500, "SHOT 2")
let dir = "/tmp/slots-research/out"
try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
let p1 = "\(dir)/shot 1.png", p2 = "\(dir)/shot-2.png"
FileManager.default.createFile(atPath: p1, contents: red)
FileManager.default.createFile(atPath: p2, contents: blue)

func item(_ pairs: [(NSPasteboard.PasteboardType, Any)]) -> NSPasteboardItem {
    let it = NSPasteboardItem()
    for (t, v) in pairs {
        if let d = v as? Data { it.setData(d, forType: t) } else { it.setString(v as! String, forType: t) }
    }
    return it
}

switch mode {
case "readonly": break
default: pb.clearContents()
}
switch mode {
case "png": pb.writeObjects([item([(.png, red)])])
case "tiff": pb.writeObjects([item([(.tiff, NSImage(data: red)!.tiffRepresentation!)])])
case "png+text": pb.writeObjects([item([(.png, red), (.string, "Comment for shot 1")])])
case "text+png": pb.writeObjects([item([(.string, "Comment for shot 1"), (.png, red)])])
case "png+html":
    let b64 = red.base64EncodedString()
    pb.writeObjects([item([(.png, red),
                           (.html, "<p>Comment for shot 1</p><img src=\"data:image/png;base64,\(b64)\">"),
                           (.string, "Comment for shot 1")])])
case "two-png": pb.writeObjects([item([(.png, red), (.string, "Comment 1")]),
                                 item([(.png, blue), (.string, "Comment 2")])])
case "files": pb.writeObjects([URL(fileURLWithPath: p1) as NSURL, URL(fileURLWithPath: p2) as NSURL])
case "paths": pb.writeObjects([item([(.string, "Comment 1\n\(p1.replacingOccurrences(of: " ", with: "\\ "))\nComment 2\n\(p2)")])])
case "nsimage": pb.writeObjects([NSImage(data: red)!])
default: break
}

print("== mode: \(mode)")
print("pasteboard.types (legacy, first item): \(pb.types?.map { $0.rawValue } ?? [])")
for (i, it) in (pb.pasteboardItems ?? []).enumerated() {
    print("item[\(i)] types: \(it.types.map { $0.rawValue })")
}
// Bun.Image.fromClipboard / Claude Code: [pb dataForType:] over a UTI list, PNG first, TIFF last.
for t in ["public.png", "public.tiff"] {
    if let d = pb.data(forType: NSPasteboard.PasteboardType(t)) {
        let img = NSImage(data: d)
        print("pb.data(forType: \(t)) -> \(d.count) bytes, \(Int(img?.size.width ?? 0))px wide")
    } else { print("pb.data(forType: \(t)) -> nil") }
}
// Chromium/WebKit-style NSImage(pasteboard:) — first image the system can build.
if let img = NSImage(pasteboard: pb) { print("NSImage(pasteboard:) -> \(Int(img.size.width))px wide") } else { print("NSImage(pasteboard:) -> nil") }
// readObjects(NSImage) — one per item?
let imgs = pb.readObjects(forClasses: [NSImage.self]) as? [NSImage] ?? []
print("readObjects(NSImage) -> \(imgs.count) image(s): \(imgs.map { Int($0.size.width) })")
let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
print("readObjects(file NSURL) -> \(urls.map { $0.path })")
print("pb.string(forType: .string) -> \(pb.string(forType: .string).map { "\"\($0)\"" } ?? "nil")")
// Ghostty getOpinionatedStringContents(): per item, file URL path (escaped) else string, joined by " ".
let ghostty = (pb.pasteboardItems ?? []).compactMap { it -> String? in
    if let s = it.string(forType: .fileURL), let u = URL(string: s), u.isFileURL {
        return u.path.replacingOccurrences(of: " ", with: "\\ ")
    }
    return it.string(forType: .string)
}
print("ghostty-like paste text -> \(ghostty.isEmpty ? "nil (no paste)" : "\"" + ghostty.joined(separator: " ") + "\"")")
