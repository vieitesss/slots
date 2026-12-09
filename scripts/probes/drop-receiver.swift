// A window that accepts any drop and logs what arrived: item types, file names, pixel sizes,
// and any file promises. Logs to stdout and /tmp/drop-receiver.log; prints READY with the
// window centre in CGEvent coordinates, so a driven drag knows where to release.
// Run: swift scripts/probes/drop-receiver.swift

import AppKit
import Foundation
import UniformTypeIdentifiers

let logPath = "/tmp/drop-receiver.log"
try? "".write(toFile: logPath, atomically: true, encoding: .utf8)

func log(_ msg: String) {
    let line = msg + "\n"
    if let h = FileHandle(forWritingAtPath: logPath) {
        h.seekToEndOfFile()
        h.write(line.data(using: .utf8)!)
        h.closeFile()
    } else {
        try? line.write(toFile: logPath, atomically: true, encoding: .utf8)
    }
    fputs(line, stdout)
    fflush(stdout)
}

func pngPixelSize(at url: URL) -> String {
    guard let data = try? Data(contentsOf: url),
          let rep = NSBitmapImageRep(data: data) else { return "unreadable" }
    return "\(rep.pixelsWide)x\(rep.pixelsHigh)"
}

func pngPixelSize(data: Data) -> String {
    guard let rep = NSBitmapImageRep(data: data) else { return "unreadable" }
    return "\(rep.pixelsWide)x\(rep.pixelsHigh)"
}

final class DropView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        var types: [NSPasteboard.PasteboardType] = [
            .fileURL,
            .png,
            .tiff,
            .string,
            NSPasteboard.PasteboardType("public.file-url"),
            NSPasteboard.PasteboardType("public.png"),
        ]
        types.append(contentsOf: NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
        registerForDraggedTypes(types)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemIndigo.withAlphaComponent(0.85).setFill()
        dirtyRect.fill()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        log("DRAG_ENTERED types=\(sender.draggingPasteboard.types?.map(\.rawValue) ?? [])")
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        let items = pb.pasteboardItems ?? []
        log("DROP_RECEIVED itemCount=\(items.count)")
        for (i, item) in items.enumerated() {
            let types = item.types.map(\.rawValue)
            var urlStr = "nil"
            var fileName = "nil"
            var urlPx = "nil"
            if let s = item.string(forType: .fileURL), let u = URL(string: s) {
                let fileURL = u.isFileURL ? u.standardizedFileURL : u
                urlStr = fileURL.path
                fileName = fileURL.lastPathComponent
                urlPx = pngPixelSize(at: fileURL)
            }
            var pngPx = "nil"
            if let d = item.data(forType: .png) {
                pngPx = pngPixelSize(data: d)
            }
            let hasText = item.string(forType: .string) != nil
            log("  ITEM[\(i)] types=\(types) fileName=\(fileName) urlPath=\(urlStr) urlPx=\(urlPx) pngPx=\(pngPx) hasText=\(hasText)")
        }
        // Also try NSFilePromiseReceiver if present
        if let promises = pb.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver], !promises.isEmpty {
            log("  FILE_PROMISES count=\(promises.count)")
            let dest = URL(fileURLWithPath: "/tmp/drop-promises-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
            let q = OperationQueue()
            for (i, p) in promises.enumerated() {
                log("    PROMISE[\(i)] fileTypes=\(p.fileTypes) fileNames=\(p.fileNames)")
                p.receivePromisedFiles(atDestination: dest, options: [:], operationQueue: q) { url, err in
                    if let err {
                        log("    PROMISE[\(i)] ERROR=\(err)")
                    } else {
                        log("    PROMISE[\(i)] RECEIVED fileName=\(url.lastPathComponent) path=\(url.path) px=\(pngPixelSize(at: url))")
                    }
                }
            }
        }
        return true
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let screen = NSScreen.main!.frame
// Place at top-left of screen (AppKit coords: y=0 is bottom)
let winFrame = NSRect(x: 40, y: screen.height - 340, width: 260, height: 260)
let win = NSWindow(
    contentRect: winFrame,
    styleMask: [.titled, .closable],
    backing: .buffered,
    defer: false
)
win.title = "SlotsDropReceiver"
win.level = .popUpMenu
win.contentView = DropView(frame: NSRect(origin: .zero, size: winFrame.size))
win.makeKeyAndOrderFront(nil)
// Print CG coords (y=0 at top) of window center
let cgCenterX = winFrame.midX
let cgCenterY = screen.height - winFrame.midY
log("READY cgCenter=(\(cgCenterX),\(cgCenterY)) screenH=\(screen.height)")
app.run()
