// PROTOTYPE: throwaway. In-memory model, no persistence.
import AppKit
import Observation
import PaperKit
import SwiftUI

func log(_ s: String) { FileHandle.standardError.write(("[proto] " + s + "\n").data(using: .utf8)!) }

enum Variant: String, CaseIterable { case A, B, C }

enum Surface: String, CaseIterable, Identifiable {
  case capture, preview, editor
  var id: String { rawValue }
  var title: String { rawValue.capitalized }

  func name(_ v: Variant) -> String {
    switch (self, v) {
    case (.capture, .A): "Mode bar (⌘⇧5-style)"
    case (.capture, .B): "Direct crosshair"
    case (.capture, .C): "Freeze-frame + loupe"
    case (.preview, .A): "Corner card"
    case (.preview, .B): "Capsule + Slot rail"
    case (.preview, .C): "Morphing bubble"
    case (.editor, .A): "Document window"
    case (.editor, .B): "Floating glass HUD"
    case (.editor, .C): "In place"
    }
  }
}

struct ShotSnapshot {
  var image: CGImage
  var scale: CGFloat
  var screenFrame: CGRect
  var markup: PaperMarkup
  var crop: CGRect?
}

@MainActor @Observable final class Shot: Identifiable {
  let id = UUID()
  var image: CGImage
  var scale: CGFloat
  /// Where the Shot was on screen, global AppKit coordinates (bottom-left origin).
  var screenFrame: CGRect
  var screenID: CGDirectDisplayID
  var markup: PaperMarkup
  /// Non-destructive crop in image points, top-left origin. nil = whole image.
  var crop: CGRect?
  var comment = ""
  /// Image + Markup + crop, used for every output (thumbnails, copy, drag).
  var flattened: CGImage
  /// Set by Re-capture so it can be undone.
  var beforeRecapture: ShotSnapshot?

  init(image: CGImage, scale: CGFloat, screenFrame: CGRect, screenID: CGDirectDisplayID) {
    self.image = image
    self.scale = scale
    self.screenFrame = screenFrame
    self.screenID = screenID
    self.flattened = image
    self.markup = PaperMarkup(bounds: CGRect(origin: .zero, size: CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)))
  }

  var pointSize: CGSize { CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale) }
  var thumbnail: NSImage { NSImage(cgImage: flattened, size: .zero) }

  func reflatten() async { flattened = await Render.flatten(self) }

  var snapshot: ShotSnapshot { ShotSnapshot(image: image, scale: scale, screenFrame: screenFrame, markup: markup, crop: crop) }

  func restore(_ s: ShotSnapshot) {
    image = s.image; scale = s.scale; screenFrame = s.screenFrame; markup = s.markup; crop = s.crop
  }

  /// Re-capture keeps the Comment, clears Markup and crop.
  func recapture(from new: Shot) {
    beforeRecapture = snapshot
    restore(ShotSnapshot(image: new.image, scale: new.scale, screenFrame: new.screenFrame,
                         markup: PaperMarkup(bounds: CGRect(origin: .zero, size: new.pointSize)), crop: nil))
    screenID = new.screenID
    flattened = image
  }

  func undoRecapture() {
    guard let s = beforeRecapture else { return }
    restore(s)
    beforeRecapture = nil
  }
}

@MainActor @Observable final class Store {
  static let shared = Store()

  var slots: [[Shot]] = Array(repeating: [], count: 5)
  var names = (1...5).map { "Slot \($0)" }
  var current = 0
  var lastAction = "Ready"
  var variants: [Surface: Variant] = [:]

  init() {
    for s in Surface.allCases {
      variants[s] = UserDefaults.standard.string(forKey: "proto.variant.\(s.rawValue)").flatMap(Variant.init) ?? .A
    }
    let args = CommandLine.arguments
    for (i, a) in args.enumerated() where a.hasPrefix("--") && i + 1 < args.count {
      if let s = Surface(rawValue: String(a.dropFirst(2))), let v = Variant(rawValue: args[i + 1].uppercased()) { setVariant(s, v) }
    }
  }

  func variant(_ s: Surface) -> Variant { variants[s] ?? .A }

  func setVariant(_ s: Surface, _ v: Variant) {
    variants[s] = v
    UserDefaults.standard.set(v.rawValue, forKey: "proto.variant.\(s.rawValue)")
  }

  func slotIndex(of shot: Shot) -> Int? { slots.firstIndex { $0.contains { $0 === shot } } }

  /// Filing appends to the end of the Slot and makes it the Current Slot.
  func file(_ shot: Shot, into slot: Int? = nil, how: String) {
    let i = slot ?? current
    guard slotIndex(of: shot) == nil else { return }
    slots[i].append(shot)
    current = i
    lastAction = "\(how) → \(names[i])"
    log(lastAction)
  }

  func note(_ s: String) { lastAction = s; log(s) }
}

@MainActor enum Render {
  /// Draws the image, then the Markup, cropped. Output pixels match the capture scale.
  static func flatten(_ shot: Shot, uncropped: Bool = false) async -> CGImage {
    let s = shot.scale
    let full = CGRect(origin: .zero, size: shot.pointSize)
    let crop = uncropped ? full : (shot.crop ?? full)
    let w = max(1, Int((crop.width * s).rounded())), h = max(1, Int((crop.height * s).rounded()))
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Top-left origin in points.
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: s, y: -s)
    ctx.translateBy(x: -crop.minX, y: -crop.minY)
    ctx.saveGState()
    ctx.translateBy(x: 0, y: full.height)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(shot.image, in: full)
    ctx.restoreGState()
    await shot.markup.draw(in: ctx, frame: full)
    return ctx.makeImage()!
  }

  static func png(_ img: CGImage) -> Data {
    NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!
  }

  static func tempPNG(_ shot: Shot) -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SlotsPrototype", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let f = DateFormatter(); f.dateFormat = "HH.mm.ss"
    let url = dir.appendingPathComponent("Shot \(f.string(from: Date())).png")
    try? png(shot.flattened).write(to: url)
    return url
  }

  /// One pasteboard item: the composite PNG plus the Comment as text.
  static func copy(_ shot: Shot) async {
    await shot.reflatten()
    let item = NSPasteboardItem()
    item.setData(png(shot.flattened), forType: .png)
    if !shot.comment.isEmpty { item.setString(shot.comment, forType: .string) }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.writeObjects([item])
  }
}

final class KeyPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

@MainActor func makePanel(_ rect: NSRect, nonactivating: Bool = true) -> KeyPanel {
  let p = KeyPanel(contentRect: rect, styleMask: nonactivating ? [.borderless, .nonactivatingPanel] : [.borderless],
                   backing: .buffered, defer: false)
  p.isOpaque = false
  p.backgroundColor = .clear
  p.hasShadow = false
  p.isFloatingPanel = true
  p.hidesOnDeactivate = false
  p.isReleasedWhenClosed = false
  p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
  return p
}

final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
