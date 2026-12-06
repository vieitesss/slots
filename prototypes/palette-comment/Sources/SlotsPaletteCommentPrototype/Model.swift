// PROTOTYPE: throwaway. Answers "How do you comment on and edit a Shot from the palette?". In-memory model, sample Shots, copy and drag output. No persistence.
import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

func log(_ s: String) { FileHandle.standardError.write(("[proto] " + s + "\n").data(using: .utf8)!) }

/// How the palette lets you write a Comment and open the editor. (Capture.swift also takes a Variant; it always uses .B.)
enum Variant: String, CaseIterable, Identifiable {
  case A, B, C
  var id: String { rawValue }
  var name: String {
    switch self {
    case .A: "Inline Comment + Edit button"
    case .B: "Composer + hover toolbar"
    case .C: "Focus in place"
    }
  }
}

@MainActor @Observable final class Shot: Identifiable {
  let id = UUID()
  var image: CGImage
  var scale: CGFloat
  var screenFrame: CGRect
  var screenID: CGDirectDisplayID
  var comment = ""
  let created = Date()

  init(image: CGImage, scale: CGFloat, screenFrame: CGRect, screenID: CGDirectDisplayID) {
    self.image = image
    self.scale = scale
    self.screenFrame = screenFrame
    self.screenID = screenID
  }

  var pointSize: CGSize { CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale) }
  var nsImage: NSImage { NSImage(cgImage: image, size: pointSize) }
  var aspect: CGFloat { CGFloat(image.width) / CGFloat(max(1, image.height)) }
}

@MainActor @Observable final class Store {
  static let shared = Store()

  var slots: [[Shot]] = Array(repeating: [], count: 5)
  var names = (1...5).map { "Slot \($0)" }
  var current = 0
  /// B: the composer is open over the large view; `draft` is its text until ↩ saves it.
  var composing = false
  var draft = ""
  /// C: the selected Shot is focused in place (stack and chips hidden, Comment open).
  var focusing = false
  /// The palette's Comment text view has keyboard focus (mirrors the window's first responder).
  var typing = false
  /// B: the pointer is over the large view, so its toolbar shows.
  var overStage = false
  /// The Slot the palette is showing.
  var viewing = 0
  /// Decided in the slot browser ticket: viewing a Slot makes it Current.
  let viewingSetsCurrent = true
  var selected: Shot?
  /// The Shot under the pointer in the palette's carousel; it comes forward like the selected one.
  var hovered: Shot?
  /// The pointer is over the palette's carousel, so the scroll wheel moves the selection.
  var overCarousel = false
  /// The palette's key hints show only after pressing "?".
  var showingKeys = false
  /// Which drop target is lit (view-local state lives here: this toolchain has no SwiftUI macro plugin for @State).
  var dropTarget: String?
  var renameText = ""
  let iconShowsNumber = true
  var renaming: Int?
  var confirmingClear: Int?
  var lastDeleted: (shot: Shot, slot: Int, index: Int)?
  var lastAction = "Ready"
  var variant: Variant = UserDefaults.standard.string(forKey: "proto.paletteComment.variant").flatMap(Variant.init) ?? .A {
    didSet { UserDefaults.standard.set(variant.rawValue, forKey: "proto.paletteComment.variant") }
  }
  func target(_ key: String) -> Binding<Bool> {
    Binding(get: { self.dropTarget == key }, set: { if $0 { self.dropTarget = key } else if self.dropTarget == key { self.dropTarget = nil } })
  }

  /// The Shot being dragged from inside Slots, so drop targets can tell a move from a foreign file.
  @ObservationIgnored var dragging: Shot?

  init() {
    if let i = CommandLine.arguments.firstIndex(of: "--variant"), i + 1 < CommandLine.arguments.count,
       let v = Variant(rawValue: CommandLine.arguments[i + 1].uppercased()) { variant = v }
    Sample.seed(self)
  }

  func slotIndex(of shot: Shot) -> Int? { slots.firstIndex { $0.contains { $0 === shot } } }

  func view(_ i: Int) {
    viewing = i
    if viewingSetsCurrent { current = i }
    if let s = selected, slotIndex(of: s) != i { selected = slots[i].first }
    if selected == nil { selected = slots[i].first }
  }

  func makeCurrent(_ i: Int) { current = i; note("Current Slot → \(i + 1) \(names[i])") }

  func file(_ shot: Shot) {
    slots[current].append(shot)
    selected = shot
    note("Captured → \(names[current])")
  }

  /// Moves a Shot to another Slot (appended) or to a position in its own Slot.
  func move(_ shot: Shot, to slot: Int, before target: Shot? = nil) {
    guard let from = slotIndex(of: shot), let fromIndex = slots[from].firstIndex(where: { $0 === shot }) else { return }
    if target === shot { return }
    slots[from].remove(at: fromIndex)
    let index = target.flatMap { t in slots[slot].firstIndex { $0 === t } } ?? slots[slot].count
    slots[slot].insert(shot, at: index)
    note(from == slot ? "Reordered in \(names[slot]) → position \(index + 1)" : "Moved to \(names[slot])")
  }

  /// Moves the selection `d` Shots along the viewed Slot, stopping at either end.
  func step(_ d: Int) {
    let shots = slots[viewing]
    guard let s = selected, let i = shots.firstIndex(where: { $0 === s }), shots.indices.contains(i + d) else { return }
    selected = shots[i + d]
  }

  func nudge(_ shot: Shot, by d: Int) {
    guard let s = slotIndex(of: shot), let i = slots[s].firstIndex(where: { $0 === shot }) else { return }
    let j = i + d
    guard slots[s].indices.contains(j) else { return }
    slots[s].swapAt(i, j)
    note("Reordered in \(names[s]) → position \(j + 1)")
  }

  func delete(_ shot: Shot) {
    guard let s = slotIndex(of: shot), let i = slots[s].firstIndex(where: { $0 === shot }) else { return }
    slots[s].remove(at: i)
    lastDeleted = (shot, s, i)
    if selected === shot { selected = slots[s].indices.contains(i) ? slots[s][i] : slots[s].last }
    note("Deleted Shot from \(names[s])")
    let deleted = shot
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(8))
      if self.lastDeleted?.shot === deleted { self.lastDeleted = nil }
    }
  }

  func undoDelete() {
    guard let d = lastDeleted else { return }
    slots[d.slot].insert(d.shot, at: min(d.index, slots[d.slot].count))
    selected = d.shot
    lastDeleted = nil
    note("Undid delete")
  }

  func clear(_ i: Int) {
    let n = slots[i].count
    slots[i] = []
    if let s = selected, slotIndex(of: s) == nil { selected = nil }
    confirmingClear = nil
    note("Cleared \(names[i]) (\(n) Shots)")
  }

  func rename(_ i: Int, to name: String) {
    let t = name.trimmingCharacters(in: .whitespaces)
    names[i] = t.isEmpty ? "Slot \(i + 1)" : t
    renaming = nil
    note("Renamed Slot \(i + 1) → \(names[i])")
  }

  func note(_ s: String) { lastAction = s; log(s) }
}

// MARK: - Output: copy and drag give the same files

@MainActor enum Output {
  static let dir: URL = {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("SlotsPaletteCommentPrototype", isDirectory: true)
    try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
  }()

  static func slug(_ s: String) -> String {
    s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
  }

  static func write(_ img: CGImage, name: String) -> URL {
    let url = dir.appendingPathComponent(UUID().uuidString.prefix(8) + "-" + name + ".png")
    try? png(img).write(to: url)
    return url
  }

  static func png(_ img: CGImage) -> Data { NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])! }

  static func fileName(_ shot: Shot) -> String {
    guard let s = Store.shared.slotIndex(of: shot), let i = Store.shared.slots[s].firstIndex(where: { $0 === shot }) else { return "shot" }
    return slug(Store.shared.names[s]) + "-\(i + 1)"
  }

  /// Copy / drag of a Shot: the image with its Comment drawn into a Comment band.
  static func shotFile(_ shot: Shot) -> URL { write(banded(shot.image, comment: shot.comment, label: nil), name: fileName(shot)) }

  /// Copy / drag of a Slot: one combined image (the per-Shot-files option is out of scope here).
  static func slotFile(_ i: Int) -> URL? {
    let shots = Store.shared.slots[i]
    guard !shots.isEmpty else { return nil }
    let parts = shots.enumerated().map { banded($0.element.image, comment: $0.element.comment, label: "\($0.offset + 1)/\(shots.count)") }
    return write(stack(parts), name: slug(Store.shared.names[i]))
  }

  static func put(_ urls: [URL]) {
    let items = urls.map { url -> NSPasteboardItem in
      let item = NSPasteboardItem()
      item.setString(url.absoluteString, forType: .fileURL)
      if let d = try? Data(contentsOf: url) { item.setData(d, forType: .png) }
      return item
    }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.writeObjects(items)
  }

  static func copy(_ shot: Shot) { put([shotFile(shot)]); Store.shared.note("Copied Shot + Comment") }
  static func copyImage(_ shot: Shot) { put([write(shot.image, name: fileName(shot))]); Store.shared.note("Copied image") }
  static func copyComment(_ shot: Shot) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(shot.comment, forType: .string)
    Store.shared.note("Copied Comment")
  }
  static func copySlot(_ i: Int) {
    guard let url = slotFile(i) else { return }
    put([url]); Store.shared.note("Copied \(Store.shared.names[i])")
  }
  static func copySlotComments(_ i: Int) {
    let shots = Store.shared.slots[i]
    let text = shots.enumerated().filter { !$0.element.comment.isEmpty }
      .map { "\($0.offset + 1)/\(shots.count)\n\($0.element.comment)" }.joined(separator: "\n\n")
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    Store.shared.note("Copied \(Store.shared.names[i]) Comments")
  }

  static func dragShot(_ shot: Shot) -> NSItemProvider {
    Store.shared.dragging = shot
    Store.shared.note("Dragging Shot")
    return NSItemProvider(contentsOf: shotFile(shot)) ?? NSItemProvider()
  }

  static func dragSlot(_ i: Int) -> NSItemProvider {
    Store.shared.dragging = nil
    guard let url = slotFile(i) else { return NSItemProvider() }
    Store.shared.note("Dragging \(Store.shared.names[i])")
    return NSItemProvider(contentsOf: url) ?? NSItemProvider()
  }

  static func banded(_ img: CGImage, comment: String, label: String?) -> CGImage {
    let text = [label, comment.isEmpty ? nil : comment].compactMap { $0 }.joined(separator: "\n")
    if text.isEmpty { return img }
    let width = max(img.width, 800)
    let fontSize = max(32, CGFloat(max(img.width, img.height)) / 48)
    let pad = fontSize
    let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
    let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor(white: 0.08, alpha: 1)])
    let textH = ceil(attr.boundingRect(with: CGSize(width: CGFloat(width) - 2 * pad, height: .greatestFiniteMagnitude),
                                        options: [.usesLineFragmentOrigin]).height)
    let bandH = Int(textH + 2 * pad)
    let h = img.height + bandH
    let ctx = CGContext(data: nil, width: width, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(NSColor(white: 0.96, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: h))
    ctx.draw(img, in: CGRect(x: (width - img.width) / 2, y: bandH, width: img.width, height: img.height))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    attr.draw(with: CGRect(x: pad, y: pad, width: CGFloat(width) - 2 * pad, height: textH), options: [.usesLineFragmentOrigin])
    NSGraphicsContext.restoreGraphicsState()
    return ctx.makeImage()!
  }

  static func stack(_ parts: [CGImage]) -> CGImage {
    let gap = 24
    let width = parts.map(\.width).max() ?? 1
    let h = parts.map(\.height).reduce(0, +) + gap * (parts.count - 1)
    let ctx = CGContext(data: nil, width: width, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(NSColor(white: 0.85, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: h))
    var y = h
    for p in parts {
      y -= p.height
      ctx.draw(p, in: CGRect(x: (width - p.width) / 2, y: y, width: p.width, height: p.height))
      y -= gap
    }
    return ctx.makeImage()!
  }
}

// MARK: - Sample data so every variant opens populated

@MainActor enum Sample {
  static func seed(_ store: Store) {
    store.names = ["Login bug", "Onboarding copy", "Slot 3", "Dark mode", "Perf traces"]
    let plan: [[(String, NSColor, CGSize, String)]] = [
      [("Sign in — 500", .systemRed, CGSize(width: 1280, height: 800), "Clicking Sign in shows this 500 page.\nExpected: redirect to /home."),
       ("Network", .systemBlue, CGSize(width: 900, height: 520), "POST /session returns 500 with an empty body."),
       ("Console", .systemOrange, CGSize(width: 700, height: 360), ""),
       ("Retry dialog", .systemPurple, CGSize(width: 420, height: 300), "After retry the dialog never closes.")],
      [("Welcome", .systemTeal, CGSize(width: 1100, height: 720), "Headline is cut off at 1280 px."),
       ("Step 2", .systemGreen, CGSize(width: 1100, height: 720), "Typo: \"recieve\"."),
       ("Tall sheet", .systemIndigo, CGSize(width: 480, height: 900), "")],
      [],
      [("Settings", .darkGray, CGSize(width: 1000, height: 640), "Toggle label is invisible in dark mode."),
       ("Sidebar", .black, CGSize(width: 600, height: 700), "Selection colour too low contrast.")],
      [("Trace 1", .systemPink, CGSize(width: 1400, height: 500), "Main thread blocked 340 ms."),
       ("Trace 2", .systemPink, CGSize(width: 1400, height: 500), ""),
       ("Flame", .systemYellow, CGSize(width: 1200, height: 700), "JSON decode dominates."),
       ("Memory", .systemBrown, CGSize(width: 800, height: 600), ""),
       ("Leaks", .systemMint, CGSize(width: 800, height: 600), "Leak in ImageCache."),
       ("Timeline", .systemCyan, CGSize(width: 1600, height: 420), ""),
       ("Hitch", .systemRed, CGSize(width: 640, height: 640), "Scroll hitch on first load.")],
    ]
    for (i, shots) in plan.enumerated() {
      store.slots[i] = shots.map { title, color, size, comment in
        let s = Shot(image: fake(title, color, size), scale: 2, screenFrame: CGRect(origin: .zero, size: size), screenID: CGMainDisplayID())
        s.comment = comment
        return s
      }
    }
    store.selected = store.slots[0].first
  }

  /// A fake app window: title bar, sidebar, text lines, a coloured hero block.
  static func fake(_ title: String, _ color: NSColor, _ size: CGSize) -> CGImage {
    let w = Int(size.width * 2), h = Int(size.height * 2)
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: 2, y: 2)
    let W = size.width, H = size.height
    ctx.setFillColor(NSColor(white: 0.98, alpha: 1).cgColor); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    ctx.setFillColor(NSColor(white: 0.9, alpha: 1).cgColor); ctx.fill(CGRect(x: 0, y: H - 36, width: W, height: 36))
    for (k, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
      ctx.setFillColor(c.cgColor); ctx.fillEllipse(in: CGRect(x: 14 + CGFloat(k) * 20, y: H - 24, width: 12, height: 12))
    }
    let side = min(200, W * 0.22)
    ctx.setFillColor(NSColor(white: 0.93, alpha: 1).cgColor); ctx.fill(CGRect(x: 0, y: 0, width: side, height: H - 36))
    ctx.setFillColor(NSColor(white: 0.8, alpha: 1).cgColor)
    var y = H - 70.0
    while y > 20 { ctx.fill(CGRect(x: 16, y: y, width: side - 40, height: 8)); y -= 26 }
    ctx.setFillColor(color.withAlphaComponent(0.85).cgColor)
    let hero = CGRect(x: side + 24, y: H - 36 - 24 - H * 0.35, width: W - side - 48, height: H * 0.35)
    ctx.fill(hero)
    ctx.setFillColor(NSColor(white: 0.82, alpha: 1).cgColor)
    y = hero.minY - 30
    var k = 0
    while y > 20 { ctx.fill(CGRect(x: side + 24, y: y, width: (W - side - 48) * (k % 3 == 2 ? 0.6 : 0.95), height: 9)); y -= 22; k += 1 }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    let attr = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: min(64, hero.height * 0.4), weight: .bold),
                                                              .foregroundColor: NSColor.white])
    attr.draw(at: CGPoint(x: hero.minX + 20, y: hero.minY + 16))
    NSGraphicsContext.restoreGraphicsState()
    return ctx.makeImage()!
  }
}

// MARK: - Window helpers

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
