// PROTOTYPE: throwaway. In-memory state: one Shot with its Markup, the tool state, and the switcher's choices.
// Nothing is saved except the switcher's last choices.
import AppKit
import Observation
import ScreenCaptureKit
import SwiftUI

func log(_ s: String) { FileHandle.standardError.write(("[proto] " + s + "\n").data(using: .utf8)!) }

/// The three ways of working the tools that this prototype compares.
enum ToolVariant: String, CaseIterable {
  case A, B, C
  var name: String {
    switch self {
    case .A: "Select tool · style popover"
    case .B: "No Select tool · palette in column"
    case .C: "One-shot tools · bar at the mark"
    }
  }
}

enum Tool: Hashable {
  case select
  case draw(Mark.Kind)

  static let drawing: [Tool] = Mark.Kind.allCases.map { .draw($0) }
  var kind: Mark.Kind? { if case .draw(let k) = self { k } else { nil } }
  var symbol: String { kind?.symbol ?? "cursorarrow" }
  var title: String { kind?.title ?? "Select" }
  var key: String { kind?.key ?? "v" }
}

/// The crop designs this prototype compares. All three have large handles, draggable edges, and nothing clipped.
enum CropStyle: String, CaseIterable {
  case margin, redraw, both
  var name: String {
    switch self {
    case .margin: "Room around the image"
    case .redraw: "Drag outside to draw a new box"
    case .both: "Room around + draw a new box"
    }
  }
  /// The image shrinks while cropping so the handles have room around it.
  var hasMargin: Bool { self != .redraw }
  /// Dragging outside the box draws a new one.
  var redraws: Bool { self != .margin }
}

enum SizePreset: String, CaseIterable {
  case tiny, small, medium, wide, tall, full
  var title: String {
    switch self {
    case .tiny: "Tiny"
    case .small: "Small"
    case .medium: "Medium"
    case .wide: "Very wide"
    case .tall: "Very tall"
    case .full: "Full screen"
    }
  }

  func size(in screen: CGSize) -> CGSize {
    switch self {
    case .tiny: CGSize(width: 96, height: 64)
    case .small: CGSize(width: 340, height: 190)
    case .medium: CGSize(width: 900, height: 560)
    case .wide: CGSize(width: screen.width, height: 150)
    case .tall: CGSize(width: 440, height: screen.height)
    case .full: screen
    }
  }
}

/// One undo step: everything about the Shot that Markup, crop, and Re-capture change. The Comment has its own undo.
struct Snapshot {
  var marks: [Mark]
  var image: CGImage
  var crop: CGRect?
  /// This step is a Re-capture, so the Undo chip shows while it is on top.
  var recapture = false
}

@MainActor @Observable final class Shot {
  var image: CGImage
  let scale: CGFloat
  /// Non-destructive crop in image points, top-left origin. nil = whole image.
  var crop: CGRect?
  var comment = ""
  var marks: [Mark] = []

  init(image: CGImage, scale: CGFloat) {
    self.image = image
    self.scale = scale
  }

  var pointSize: CGSize { CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale) }
  var visibleSize: CGSize { crop?.size ?? pointSize }
  var fullImage: NSImage { NSImage(cgImage: image, size: pointSize) }

  var visibleCG: CGImage {
    guard let c = crop else { return image }
    let px = CGRect(x: c.minX * scale, y: c.minY * scale, width: c.width * scale, height: c.height * scale).integral
    return image.cropping(to: px) ?? image
  }

  var visibleImage: NSImage { NSImage(cgImage: visibleCG, size: visibleSize) }
}

/// Style for the next mark of one kind. Restyling a selected mark also updates its kind's style.
struct Style: Equatable {
  var ink = Ink.red
  var weight = Weight.medium
  var filled = false
  var zoom: CGFloat = 2
}

enum DragMode {
  case none
  case move(Mark, CGPoint)
  case resize(Mark, Mark.Handle)
  case draw
  case text(CGPoint)
}

@MainActor @Observable final class Store {
  static let shared = Store()

  var variant: ToolVariant { didSet { remember(); variantChanged() } }
  var preset: SizePreset { didSet { remember() } }
  var cropStyle: CropStyle { didSet { remember() } }
  /// false: a fresh capture opened from the Preview. true: a Shot already filed into a Slot.
  var saved = false
  var shot: Shot
  var names = ["Inbox", "Login bug", "Slot 3", "Onboarding redesign", "Slot 5"]
  var current = 1
  var destination = 1
  var savedSlot = 1

  // MARK: Markup state
  var tool: Tool = .select
  /// Variant C only: the tool stays on after a mark.
  var toolLocked = false
  /// Each tool remembers its own style. The highlighter starts yellow.
  var styles: [Mark.Kind: Style] = [.highlighter: Style(ink: .yellow)]
  /// The last drawing tool picked. Its style shows while Select is on and nothing is selected.
  var lastKind: Mark.Kind = .arrow
  var selection: UUID?
  var hover: UUID?
  var hoverHandle: Mark.Handle?
  var draft: Mark?
  var editingText: UUID?
  var dragging = false
  var stylePopover = false
  var undoStack: [Snapshot] = []
  var redoStack: [Snapshot] = []
  @ObservationIgnored var mode = DragMode.none
  @ObservationIgnored var pressed = false
  @ObservationIgnored var changed = false
  @ObservationIgnored var newText = false
  @ObservationIgnored var textBefore = ""
  @ObservationIgnored var lastTap: (time: Date, id: UUID)?

  var cropping = false
  var cropDraft = CGRect.zero
  @ObservationIgnored var cropDragStart: CGRect?
  /// The Undo chip shows while the last change is a Re-capture. It and ⌘Z undo the same step.
  var showUndoRecapture: Bool { undoStack.last?.recapture == true }
  var editorOpen = false
  var lastAction = "Ready"
  var screenSize: CGSize = CGSize(width: 1512, height: 982)
  @ObservationIgnored var screen: (image: CGImage, scale: CGFloat)?
  @ObservationIgnored var regionShift = 0

  init() {
    let d = UserDefaults.standard
    variant = d.string(forKey: "proto.markup.variant").flatMap(ToolVariant.init) ?? .C
    preset = d.string(forKey: "proto.markup.preset").flatMap(SizePreset.init) ?? .medium
    cropStyle = d.string(forKey: "proto.markup.crop").flatMap(CropStyle.init) ?? .both
    shot = Shot(image: Store.blank, scale: 2)
    let args = CommandLine.arguments
    for (i, a) in args.enumerated() where i + 1 < args.count {
      switch a {
      case "--variant": if let v = ToolVariant(rawValue: args[i + 1].uppercased()) { variant = v }
      case "--size": if let p = SizePreset(rawValue: args[i + 1]) { preset = p }
      case "--crop": if let c = CropStyle(rawValue: args[i + 1]) { cropStyle = c }
      default: break
      }
    }
    if args.contains("--saved") { saved = true }
    variantChanged()
  }

  private func remember() {
    let d = UserDefaults.standard
    d.set(variant.rawValue, forKey: "proto.markup.variant")
    d.set(preset.rawValue, forKey: "proto.markup.preset")
    d.set(cropStyle.rawValue, forKey: "proto.markup.crop")
  }

  private func variantChanged() {
    toolLocked = false
    stylePopover = false
    if variant == .B, tool == .select { tool = .draw(.arrow) }
  }

  static let blank: CGImage = {
    let ctx = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return ctx.makeImage()!
  }()

  /// What the layout sizes against: the whole image while cropping, the cropped part otherwise.
  var layoutContent: CGSize { cropping ? shot.pointSize : shot.visibleSize }
  var full: CGRect { CGRect(origin: .zero, size: shot.pointSize) }

  func note(_ s: String) { lastAction = s; log(s) }

  // MARK: Markup lookups

  func index(_ id: UUID) -> Int? { shot.marks.firstIndex { $0.id == id } }
  func mark(_ id: UUID) -> Mark? { index(id).map { shot.marks[$0] } }
  var selectedMark: Mark? { selection.flatMap(mark) }
  /// The kind the style controls apply to: the selected mark, else the active tool, else the last tool picked.
  var styleKind: Mark.Kind { selectedMark?.kind ?? tool.kind ?? lastKind }
  var shownStyle: Style {
    guard let m = selectedMark else { return styles[styleKind] ?? Style() }
    return Style(ink: m.ink, weight: m.weight, filled: m.filled, zoom: m.zoom)
  }

  func replace(_ m: Mark) { if let i = index(m.id) { shot.marks[i] = m } }

  func newMark(_ kind: Mark.Kind, at p: CGPoint) -> Mark {
    let s = styles[kind] ?? Style()
    return Mark(kind: kind, a: p, b: p, points: [p], ink: s.ink, weight: s.weight,
                filled: Mark.fillable.contains(kind) && s.filled, zoom: s.zoom, fontSize: Mark.fontSizes[s.weight.index])
  }

  // MARK: Tools

  func pick(_ t: Tool) {
    if variant == .B, t == .select { return }
    if editingText != nil { commitText() }
    if variant == .C {
      toolLocked = t == tool && t != .select ? !toolLocked : false
    }
    tool = t
    if let k = t.kind { lastKind = k }
    if t != .select { selection = nil }
    note("Tool: \(t.title)\(toolLocked ? " (kept on)" : "")")
  }

  func tool(forKey c: String) -> Tool? {
    if c == "v" { return variant == .B ? nil : .select }
    return Tool.drawing.first { $0.key == c }
  }

  /// Variant C: a tool returns to Select after one mark unless it is kept on.
  private func afterUse() { if variant == .C, !toolLocked { tool = .select } }

  // MARK: Undo

  func snapshot(recapture: Bool = false) -> Snapshot {
    Snapshot(marks: shot.marks, image: shot.image, crop: shot.crop, recapture: recapture)
  }

  func checkpoint(recapture: Bool = false) {
    undoStack.append(snapshot(recapture: recapture))
    redoStack.removeAll()
  }

  /// One stack for Markup, crop, and Re-capture: ⌘Z walks back through all of them in order.
  func undo() {
    if editingText != nil { commitText() }
    guard let prev = undoStack.popLast() else { note("Nothing to undo"); return }
    redoStack.append(snapshot(recapture: prev.recapture))
    restore(prev)
    note(prev.recapture ? "Re-capture undone" : "Undo · \(undoStack.count) left")
  }

  func redo() {
    guard let next = redoStack.popLast() else { note("Nothing to redo"); return }
    undoStack.append(snapshot(recapture: next.recapture))
    restore(next)
    note(next.recapture ? "Re-capture redone" : "Redo · \(redoStack.count) left")
  }

  private func restore(_ s: Snapshot) {
    withAnimation(.snappy) {
      cropping = false
      shot.image = s.image
      shot.crop = s.crop
      shot.marks = s.marks
    }
    if let id = selection, index(id) == nil { selection = nil }
  }

  // MARK: Pointer on the Shot (display points in, image points inside)

  func down(_ d: CGPoint, map: Mapper) {
    let p = map.i(d)
    if editingText != nil { commitText() }
    NSApp.keyWindow?.makeFirstResponder(nil)
    stylePopover = false
    changed = false
    dragging = true
    if let s = selectedMark, let h = s.handle(at: p, tol: 7 / map.k) { mode = .resize(s, h); return }
    let hit = shot.marks.last { $0.hit(p, tol: 5 / map.k) }
    if tool == .draw(.text), let h = hit, h.kind == .text { beginEditing(h.id); mode = .none; return }
    let picks = tool == .select || (variant == .B && !NSEvent.modifierFlags.contains(.option))
    if picks, let h = hit {
      selection = h.id
      mode = .move(h, p)
      return
    }
    selection = nil
    guard let kind = tool.kind else { mode = .none; return }
    if kind == .text { mode = .text(p); return }
    draft = newMark(kind, at: p)
    mode = .draw
  }

  func drag(_ d: CGPoint, map: Mapper) {
    let p = map.i(d)
    let shift = NSEvent.modifierFlags.contains(.shift)
    switch mode {
    case .move(let m, let start):
      let delta = CGSize(width: p.x - start.x, height: p.y - start.y)
      guard changed || hypot(delta.width, delta.height) * map.k > 2 else { return }
      touch()
      replace(m.moved(by: delta))
    case .resize(let m, let h):
      touch()
      replace(m.resized(h, to: p, constrain: shift))
    case .draw:
      draft?.extend(to: p, constrain: shift)
    default: break
    }
  }

  func up(_ d: CGPoint, map: Mapper) {
    dragging = false
    defer { mode = .none }
    switch mode {
    case .draw:
      guard let m = draft else { return }
      draft = nil
      guard m.isMeaningful(min: 3 / map.k) else { return }
      checkpoint()
      shot.marks.append(m)
      selection = m.id
      note("Drew \(m.kind.title.lowercased())")
      afterUse()
    case .text(let p):
      var m = newMark(.text, at: p)
      m.a.y -= m.fontSize * 0.6
      checkpoint()
      shot.marks.append(m)
      selection = m.id
      newText = true
      textBefore = ""
      editingText = m.id
      note("New text")
    case .move(let m, _):
      if changed { note("Moved \(m.kind.title.lowercased())"); break }
      let now = Date()
      if m.kind == .text, let t = lastTap, t.id == m.id, now.timeIntervalSince(t.time) < 0.4 { beginEditing(m.id) }
      lastTap = (now, m.id)
    case .resize(let m, _):
      if changed { note("Resized \(m.kind.title.lowercased())") }
    case .none: break
    }
  }

  private func touch() {
    if !changed { checkpoint(); changed = true }
  }

  func hoverAt(_ d: CGPoint?, map: Mapper) {
    guard let d else {
      if hover != nil { hover = nil }
      if hoverHandle != nil { hoverHandle = nil }
      return
    }
    guard !dragging else { return }
    let p = map.i(d)
    let h = selectedMark?.handle(at: p, tol: 7 / map.k)
    if h != hoverHandle { hoverHandle = h }
    let picks = tool == .select || variant == .B
    let hit = shot.marks.last { $0.hit(p, tol: 5 / map.k) && (picks || (tool == .draw(.text) && $0.kind == .text)) }
    if hit?.id != hover { hover = hit?.id }
  }

  // MARK: Text

  func beginEditing(_ id: UUID) {
    checkpoint()
    newText = false
    textBefore = mark(id)?.text ?? ""
    selection = id
    editingText = id
  }

  func commitText() {
    guard let id = editingText else { return }
    editingText = nil
    guard let i = index(id) else { return }
    let t = shot.marks[i].text
    if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      shot.marks.remove(at: i)
      selection = nil
      if newText { _ = undoStack.popLast() }
      note(newText ? "Empty text dropped" : "Text deleted")
    } else if !newText && t == textBefore {
      _ = undoStack.popLast()
    } else {
      note("Text: \(t.prefix(30))")
    }
    if newText { afterUse() }
    newText = false
  }

  // MARK: Edits from keys and controls

  func deleteSelection() {
    guard let id = selection, let i = index(id) else { return }
    checkpoint()
    let m = shot.marks.remove(at: i)
    selection = nil
    note("Deleted \(m.kind.title.lowercased())")
  }

  func nudge(_ dx: CGFloat, _ dy: CGFloat, repeating: Bool) {
    guard let m = selectedMark else { return }
    if !repeating { checkpoint() }
    replace(m.moved(by: CGSize(width: dx, height: dy)))
  }

  func escape() {
    if cropping { cancelCrop(); return }
    if stylePopover { stylePopover = false; return }
    if selection != nil { selection = nil; return }
    if variant != .B, tool != .select { tool = .select; toolLocked = false; note("Tool: Select") }
  }

  func setInk(_ v: Ink) { styles[styleKind, default: Style()].ink = v; restyle("colour \(v.rawValue)") { $0.ink = v } }

  func setWeight(_ v: Weight) {
    styles[styleKind, default: Style()].weight = v
    restyle("weight \(v.rawValue)") {
      $0.weight = v
      if $0.kind == .text { $0.fontSize = Mark.fontSizes[v.index] }
    }
  }

  func setFilled(_ v: Bool) {
    styles[styleKind, default: Style()].filled = v
    restyle(v ? "filled" : "outline") { if Mark.fillable.contains($0.kind) { $0.filled = v } }
  }

  func setZoom(_ v: CGFloat) { styles[styleKind, default: Style()].zoom = v; restyle("zoom \(Int(v))×") { if $0.kind == .loupe { $0.zoom = v } } }

  /// Restyles the selected mark, if any. The style of its kind has already changed, so the next mark of that kind matches.
  private func restyle(_ what: String, _ f: (inout Mark) -> Void) {
    guard let i = selection.flatMap(index) else { note("Next \(styleKind.title.lowercased()): \(what)"); return }
    var m = shot.marks[i]
    f(&m)
    guard m != shot.marks[i] else { return }
    checkpoint()
    shot.marks[i] = m
    note("Restyled \(m.kind.title.lowercased()): \(what)")
  }

  // MARK: Switcher helpers

  func seedSamples() {
    let r = shot.crop ?? full
    func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
    func M(_ k: Mark.Kind, _ a: CGPoint, _ b: CGPoint, _ ink: Ink, _ w: Weight = .medium) -> Mark {
      Mark(kind: k, a: a, b: b, points: [], ink: ink, weight: w)
    }
    var hl = M(.highlighter, P(0.08, 0.53), P(0.4, 0.53), .yellow)
    hl.points = stride(from: 0.08, through: 0.4, by: 0.01).map { P($0, 0.53) }
    var pen = M(.pen, .zero, .zero, .green)
    pen.points = stride(from: 0.0, through: 6.3, by: 0.15).map { t in P(0.72 + 0.06 * cos(t) + 0.012 * t, 0.5 + 0.05 * sin(t)) }
    var text = M(.text, P(0.56, 0.72), .zero, .red)
    text.text = "Clipped here"
    var label = M(.text, P(0.56, 0.08), .zero, .blue)
    label.text = "Expected"
    label.filled = true
    label.fontSize = 16
    let side = min(r.width, r.height) * 0.22
    var redact = M(.rect, P(0.5, 0.86), P(0.8, 0.93), .black)
    redact.filled = true
    checkpoint()
    shot.marks = [
      M(.rect, P(0.08, 0.12), P(0.42, 0.42), .red),
      M(.arrow, P(0.62, 0.7), P(0.44, 0.44), .red, .thick),
      text,
      M(.ellipse, P(0.55, 0.16), P(0.85, 0.36), .blue),
      label,
      hl,
      pen,
      M(.loupe, P(0.3, 0.6), P(0.3, 0.6) + CGSize(width: side, height: side), .purple),
      redact,
      M(.line, P(0.08, 0.95), P(0.4, 0.95), .orange, .thin),
    ]
    selection = nil
    note("Sample Markup: \(shot.marks.count) marks")
  }

  func clearMarks() {
    checkpoint()
    shot.marks = []
    selection = nil
    note("Markup cleared")
  }

  func modelJSON() -> String {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys]
    return String(decoding: (try? e.encode(shot.marks)) ?? Data(), as: UTF8.self)
  }

  /// The Shot as it is copied: the cropped image with its Markup drawn in, at full resolution.
  func flattened() -> CGImage? {
    let s = shot
    let size = s.visibleSize
    let map = Mapper(k: 1, o: s.crop?.origin ?? .zero)
    let view = ZStack(alignment: .topLeading) {
      Image(nsImage: s.visibleImage).resizable().frame(width: size.width, height: size.height)
      MarkupCanvas(marks: s.marks, map: map, image: s.fullImage, imageSize: s.pointSize)
    }
    .frame(width: size.width, height: size.height)
    let r = ImageRenderer(content: view)
    r.scale = s.scale
    return r.cgImage
  }

  // MARK: Screen content

  /// Grabs the main screen once so Shots show real content. Falls back to a drawn fake screen without permission.
  func loadScreen() async {
    let main = NSScreen.main!
    screenSize = main.frame.size
    if CGPreflightScreenCaptureAccess(), let grab = await Self.grab(main) {
      screen = grab
      log("using a real screen grab \(grab.image.width)×\(grab.image.height)")
    } else {
      let r = ImageRenderer(content: FakeScreen().frame(width: screenSize.width, height: screenSize.height))
      r.scale = 2
      screen = (r.cgImage ?? Self.blank, 2)
      log("no Screen Recording permission: using a drawn fake screen")
    }
    newShot()
  }

  static func grab(_ screen: NSScreen) async -> (image: CGImage, scale: CGFloat)? {
    do {
      let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
      let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! CGDirectDisplayID
      guard let display = content.displays.first(where: { $0.displayID == id }) else { return nil }
      let filter = SCContentFilter(display: display, excludingWindows: [])
      let s = CGFloat(filter.pointPixelScale)
      let cfg = SCStreamConfiguration()
      cfg.width = Int(filter.contentRect.width * s)
      cfg.height = Int(filter.contentRect.height * s)
      cfg.showsCursor = false
      cfg.captureResolution = .best
      return (try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg), s)
    } catch {
      log("screen grab failed: \(error)")
      return nil
    }
  }

  private func region(_ size: CGSize) -> CGImage {
    guard let (img, s) = screen else { return Self.blank }
    let W = screenSize.width, H = screenSize.height
    let w = min(size.width, W), h = min(size.height, H)
    let fx: [CGFloat] = [0.5, 0.15, 0.85, 0.3, 0.7], fy: [CGFloat] = [0.35, 0.6, 0.2, 0.8, 0.5]
    let k = regionShift % fx.count
    let r = CGRect(x: (W - w) * fx[k], y: (H - h) * fy[k], width: w, height: h)
    return img.cropping(to: CGRect(x: r.minX * s, y: r.minY * s, width: r.width * s, height: r.height * s).integral) ?? img
  }

  /// A new image of the current size preset. The Comment is kept; Markup starts empty.
  func newShot() {
    let comment = shot.comment
    withAnimation(.snappy) {
      cropping = false
      selection = nil
      editingText = nil
      undoStack = []
      redoStack = []
      shot = Shot(image: region(preset.size(in: screenSize)), scale: screen?.scale ?? 2)
      shot.comment = comment
    }
  }

  func setPreset(_ p: SizePreset) {
    preset = p
    newShot()
  }

  func setSaved(_ s: Bool) {
    saved = s
    undoStack = []
    redoStack = []
    if s { savedSlot = destination }
  }

  // MARK: Editor actions

  func done() {
    if editingText != nil { commitText() }
    if saved {
      note("Done · autosaved in \(names[savedSlot])")
    } else {
      savedSlot = destination
      current = destination
      saved = true
      note("Done · filed into \(names[destination]); reopening shows it as a saved Shot")
    }
    cropping = false
    selection = nil
    // Undo history lasts one editing session.
    undoStack = []
    redoStack = []
    EditorWindow.shared.hide()
  }

  func discard() {
    guard !saved else { return }
    note("Discarded; reopening shows a new Shot")
    EditorWindow.shared.hide()
    regionShift += 1
    shot.comment = ""
    newShot()
  }

  func copy() {
    if editingText != nil { commitText() }
    let item = NSPasteboardItem()
    if let img = flattened(), let png = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) {
      item.setData(png, forType: .png)
    }
    if !shot.comment.isEmpty { item.setString(shot.comment, forType: .string) }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.writeObjects([item])
    note("Copied the flattened image + Comment")
  }

  /// Simulated: hides the editor, swaps in another part of the screen, keeps the Comment, clears Markup and crop.
  /// It is one undo step, so the Undo chip and ⌘Z both bring the old image, crop, and Markup back.
  func recapture() {
    guard saved else { return }
    if editingText != nil { commitText() }
    EditorWindow.shared.hide()
    note("Re-capture (simulated): editor off screen")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [self] in
      checkpoint(recapture: true)
      regionShift += 1
      shot.image = region(preset.size(in: screenSize))
      shot.crop = nil
      shot.marks = []
      selection = nil
      cropping = false
      note("Re-captured; Comment kept, Markup and crop cleared")
      EditorWindow.shared.show()
    }
  }

  func toggleCrop() {
    if cropping { cancelCrop(); return }
    if editingText != nil { commitText() }
    selection = nil
    cropDraft = shot.crop ?? full
    withAnimation(.snappy) { cropping = true }
  }

  func applyCrop() {
    let crop = cropDraft.equalTo(full) ? nil : cropDraft
    if crop != shot.crop { checkpoint() }
    withAnimation(.snappy) {
      shot.crop = crop
      cropping = false
    }
    note("Cropped to \(Int(shot.visibleSize.width))×\(Int(shot.visibleSize.height)) pt; Markup outside is kept")
  }

  func cancelCrop() { withAnimation(.snappy) { cropping = false } }
  func resetCrop() { cropDraft = full }
}

/// Stand-in screen content when Screen Recording is not granted.
struct FakeScreen: View {
  var body: some View {
    ZStack(alignment: .topLeading) {
      LinearGradient(colors: [.indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
      ForEach(0..<4, id: \.self) { i in
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 6) { ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0).frame(width: 11) } }
          ForEach(0..<14, id: \.self) { l in
            Text("let value\(l) = compute(\(i), \(l)) // window \(i + 1), line \(l + 1)")
              .font(.system(size: 13, design: .monospaced)).foregroundStyle(.black.opacity(0.75))
          }
        }
        .padding(14)
        .frame(width: 520, height: 330, alignment: .topLeading)
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
        .offset(x: 60 + CGFloat(i) * 300, y: 60 + CGFloat(i % 2) * 360)
      }
    }
  }
}
