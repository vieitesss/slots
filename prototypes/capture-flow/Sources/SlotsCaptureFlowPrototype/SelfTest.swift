// PROTOTYPE: throwaway. `--selftest`: opens each editor variant on a synthetic Shot and saves
// a capture of only our own window plus the flattened output to /tmp/protoshots.
import AppKit
import PaperKit

@MainActor enum SelfTest {
  static var enabled: Bool { CommandLine.arguments.contains("--selftest") }

  /// 400×200 pt at 2×: red top half, blue bottom half, so orientation is obvious.
  static func syntheticShot() -> Shot {
    let w = 800, h = 400
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.3, blue: 0.9, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h / 2))
    ctx.setFillColor(CGColor(srgbRed: 0.9, green: 0.2, blue: 0.2, alpha: 1)); ctx.fill(CGRect(x: 0, y: h / 2, width: w, height: h / 2))
    let shot = Shot(image: ctx.makeImage()!, scale: 2, screenFrame: CGRect(x: 300, y: 300, width: 400, height: 200), screenID: CGMainDisplayID())
    // Green square near the top-left corner in markup coordinates.
    shot.markup.insertNewShape(configuration: ShapeConfiguration(type: .rectangle, fillColor: CGColor(srgbRed: 0, green: 0.8, blue: 0.2, alpha: 1)),
                               frame: CGRect(x: 10, y: 10, width: 60, height: 60))
    shot.comment = "Self-test Comment"
    return shot
  }

  static func run() async {
    let dir = URL(fileURLWithPath: "/tmp/protoshots")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let shot = syntheticShot()
    await shot.reflatten()
    try? Render.png(shot.flattened).write(to: dir.appendingPathComponent("flatten.png"))
    shot.crop = CGRect(x: 0, y: 0, width: 200, height: 100)
    await shot.reflatten()
    try? Render.png(shot.flattened).write(to: dir.appendingPathComponent("flatten-crop.png"))
    shot.crop = nil
    await shot.reflatten()

    for v in Variant.allCases {
      Store.shared.setVariant(.editor, v)
      EditorController.shared.open(shot, saved: false)
      try? await Task.sleep(for: .seconds(1.5))
      if let w = EditorController.shared.window {
        do {
          let (img, _) = try await Grab.window(CGWindowID(w.windowNumber))
          try Render.png(img).write(to: dir.appendingPathComponent("editor-\(v.rawValue).png"))
          log("selftest: editor \(v.rawValue) window \(Int(w.frame.width))×\(Int(w.frame.height))")
        } catch { log("selftest: grab failed \(error)") }
      }
      EditorController.shared.discard()
      try? await Task.sleep(for: .seconds(0.5))
    }
    Store.shared.setVariant(.editor, .A)

    for v in Variant.allCases {
      Store.shared.setVariant(.preview, v)
      PreviewController.shared.show(shot)
      try? await Task.sleep(for: .seconds(1))
      if let p = PreviewController.shared.panel, let (img, _) = try? await Grab.window(CGWindowID(p.windowNumber)) {
        try? Render.png(img).write(to: dir.appendingPathComponent("preview-\(v.rawValue).png"))
        log("selftest: preview \(v.rawValue) panel \(Int(p.frame.width))×\(Int(p.frame.height))")
      }
      PreviewController.shared.discard()
      try? await Task.sleep(for: .seconds(0.4))
    }
    Store.shared.setVariant(.preview, .A)
    log("selftest: done")
    NSApp.terminate(nil)
  }
}
