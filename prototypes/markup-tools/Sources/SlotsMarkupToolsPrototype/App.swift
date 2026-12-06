// PROTOTYPE: throwaway. App shell: editor panel, plain-key handling, variant switcher, and the --shots self-check.
import AppKit
import ScreenCaptureKit
import SwiftUI

final class KeyPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

@MainActor func makePanel(_ rect: NSRect, nonactivating: Bool) -> KeyPanel {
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

/// The editor is a transparent panel over the main screen's visible area.
@MainActor final class EditorWindow {
  static let shared = EditorWindow()
  var panel: KeyPanel?

  func show() {
    let vf = NSScreen.main!.visibleFrame
    if panel == nil {
      let p = makePanel(vf, nonactivating: false)
      p.level = .floating
      let host = NSHostingView(rootView: EditorRoot(store: .shared, area: vf.size))
      host.sizingOptions = []
      p.contentView = host
      panel = p
    }
    NSApp.activate()
    panel?.makeKeyAndOrderFront(nil)
    // Letter keys pick tools, so the Comment must not take focus on open.
    panel?.makeFirstResponder(nil)
    DispatchQueue.main.async { self.panel?.makeFirstResponder(nil) }
    Store.shared.editorOpen = true
  }

  func hide() {
    panel?.orderOut(nil)
    Store.shared.editorOpen = false
  }
}

/// Plain keys on the editor: tools, Delete, arrows, Return, Esc, ⌘Z. Text fields keep their keys.
@MainActor enum Keys {
  static func handle(_ e: NSEvent) -> NSEvent? {
    let s = Store.shared
    guard let window = EditorWindow.shared.panel, e.window === window else { return e }
    let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
    let code = e.keyCode
    let esc = code == 53, ret = code == 36 || code == 76
    if s.editingText != nil {
      if esc || (ret && !mods.contains(.shift)) {
        s.commitText()
        window.makeFirstResponder(nil)
        return nil
      }
      return e
    }
    // Tab and Shift-Tab move between the Shot (tool keys) and the Comment, both ways.
    let tab = code == 48 && mods.subtracting(.shift).isEmpty
    if window.firstResponder is NSTextView {
      if esc || tab { window.makeFirstResponder(nil); return nil }
      return e
    }
    if tab {
      if let comment = textView(in: window.contentView) { window.makeFirstResponder(comment) }
      return nil
    }
    let ch = e.charactersIgnoringModifiers?.lowercased() ?? ""
    if ch == "z", mods == .command { s.undo(); return nil }
    if ch == "z", mods == [.command, .shift] { s.redo(); return nil }
    if !mods.subtracting(.shift).isEmpty { return e }
    let step: CGFloat = mods.contains(.shift) ? 10 : 1
    switch code {
    case 53: s.escape()
    case 51, 117: s.deleteSelection()
    case 36, 76:
      if s.cropping { s.applyCrop() } else if let m = s.selectedMark, m.kind == .text { s.beginEditing(m.id) }
    case 123: s.nudge(-step, 0, repeating: e.isARepeat)
    case 124: s.nudge(step, 0, repeating: e.isARepeat)
    case 125: s.nudge(0, step, repeating: e.isARepeat)
    case 126: s.nudge(0, -step, repeating: e.isARepeat)
    default:
      guard mods.isEmpty else { return e }
      if ch == "c" { s.toggleCrop(); return nil }
      guard let t = s.tool(forKey: ch) else { return e }
      s.pick(t)
    }
    return nil
  }

  /// The Comment's text view: the only editable one while no text mark is being edited.
  static func textView(in v: NSView?) -> NSTextView? {
    guard let v else { return nil }
    if let t = v as? NSTextView, t.isEditable { return t }
    for sub in v.subviews { if let t = textView(in: sub) { return t } }
    return nil
  }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
  var switcher: KeyPanel?
  var monitor: Any?

  func applicationDidFinishLaunching(_ notification: Notification) {
    buildMainMenu()
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in MainActor.assumeIsolated { Keys.handle(e) } }
    Task {
      await Store.shared.loadScreen()
      if let dir = SelfCheck.directory { await SelfCheck.run(into: dir); return }
      showSwitcher()
      EditorWindow.shared.show()
      log("ready. ⌥⌘←/→ switch variant, ⌥⌘↑/↓ switch Shot size.")
    }
  }

  func showSwitcher() {
    let host = NSHostingView(rootView: SwitcherView(store: .shared))
    let size = host.fittingSize
    let vf = NSScreen.main!.visibleFrame
    let p = makePanel(CGRect(x: vf.maxX - size.width - 12, y: vf.minY + 12, width: size.width, height: size.height), nonactivating: true)
    p.level = .statusBar
    p.isMovableByWindowBackground = true
    p.contentView = host
    p.orderFrontRegardless()
    switcher = p
  }

  func buildMainMenu() {
    let main = NSMenu()
    let appItem = NSMenuItem()
    main.addItem(appItem)
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    let editItem = NSMenuItem()
    main.addItem(editItem)
    let edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z").keyEquivalentModifierMask = [.command, .shift]
    edit.addItem(.separator())
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editItem.submenu = edit
    NSApp.mainMenu = main
  }
}

@MainActor enum Switcher {
  static func step(variant d: Int) {
    let s = Store.shared, all = ToolVariant.allCases
    s.variant = all[(all.firstIndex(of: s.variant)! + d + all.count) % all.count]
    s.note("Variant \(s.variant.rawValue): \(s.variant.name)")
  }

  static func step(size d: Int) {
    let s = Store.shared, all = SizePreset.allCases
    s.setPreset(all[(all.firstIndex(of: s.preset)! + d + all.count) % all.count])
  }

  static func step(crop d: Int) {
    let s = Store.shared, all = CropStyle.allCases
    s.cropStyle = all[(all.firstIndex(of: s.cropStyle)! + d + all.count) % all.count]
    s.note("Crop: \(s.cropStyle.name)")
  }
}

/// Deliberately not Liquid Glass: this panel is scaffolding, not part of the design.
struct SwitcherView: View {
  @Bindable var store: Store
  static let longComment = """
    The Save button is clipped at narrow widths, see the right edge.
    Expected: the label wraps or the button shrinks.
    Steps: open Settings, resize the window to 600 pt, look at the footer.
    """

  var body: some View {
    let st = store.shownStyle
    VStack(alignment: .leading, spacing: 7) {
      Text("PROTOTYPE · Markup tools").font(.system(size: 11, weight: .heavy, design: .monospaced)).foregroundStyle(.yellow)
      row("Variant", "\(store.variant.rawValue)  \(store.variant.name)") { Switcher.step(variant: $0) }
      row("Size", "\(store.preset.title)  \(Int(store.shot.pointSize.width))×\(Int(store.shot.pointSize.height)) pt") { Switcher.step(size: $0) }
      row("Crop", store.cropStyle.name) { Switcher.step(crop: $0) }
      row("Shot", store.saved ? "Saved (in a Slot)" : "New (from the Preview)") { _ in store.setSaved(!store.saved) }
      Divider().overlay(.white.opacity(0.4))
      line("Tool", store.tool.title + (store.variant == .C && store.toolLocked ? " (kept on)" : ""))
      line("Style", "\(st.ink.rawValue) · \(st.weight.rawValue)\(st.filled ? " · filled" : "") · zoom \(StylePanel.zoomText(st.zoom))"
        + (store.selection == nil ? " (new marks)" : " (selected)"))
      line("Selected", selectionText)
      line("Marks", "\(store.shot.marks.count) · undo \(store.undoStack.count) · redo \(store.redoStack.count)")
      Divider().overlay(.white.opacity(0.4))
      HStack(spacing: 12) {
        Button(store.editorOpen ? "Editor open" : "Open editor") { EditorWindow.shared.show() }.buttonStyle(.plain).underline()
        Button("Other region") { store.regionShift += 1; store.newShot() }.buttonStyle(.plain).underline()
      }
      HStack(spacing: 12) {
        Button("Sample Markup") { store.seedSamples() }.buttonStyle(.plain).underline()
        Button("Clear Markup") { store.clearMarks() }.buttonStyle(.plain).underline()
        Button("Log model") { log(store.modelJSON()); store.note("Markup JSON logged to the terminal") }.buttonStyle(.plain).underline()
      }
      HStack(spacing: 12) {
        Button("Long Comment") { store.shot.comment = Self.longComment }.buttonStyle(.plain).underline()
        Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain).underline()
      }
      Text("V R E S A T D F Z tools · C crop · ⌫ delete · ←↑↓→ nudge\n↩ edit text · ⇥ Comment · esc · ⌘Z ⌘⇧Z · ⇧ constrain\n⌥⌘←→ variant · ⌥⌘↑↓ size")
        .foregroundStyle(.white.opacity(0.6))
      Text("Last: \(store.lastAction)").lineLimit(2).frame(width: 330, alignment: .leading)
    }
    .font(.system(size: 12, design: .monospaced))
    .foregroundStyle(.white)
    .padding(12)
    .background(.black, in: RoundedRectangle(cornerRadius: 6))
    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.yellow, lineWidth: 1))
    .fixedSize()
  }

  var selectionText: String {
    guard let m = store.selectedMark else { return "nothing" }
    let b = m.bounds
    var s = "\(m.kind.title.lowercased()) at \(Int(b.minX)),\(Int(b.minY)) \(Int(b.width))×\(Int(b.height))"
    if m.kind == .text { s += " \"\(m.text.prefix(12))\"" }
    return s
  }

  func line(_ title: String, _ value: String) -> some View {
    HStack(alignment: .top, spacing: 6) {
      Text(title).frame(width: 70, alignment: .leading).foregroundStyle(.white.opacity(0.6))
      Text(value).lineLimit(2).frame(width: 260, alignment: .leading)
    }
  }

  func row(_ title: String, _ value: String, _ step: @escaping (Int) -> Void) -> some View {
    HStack(spacing: 6) {
      Text(title).frame(width: 56, alignment: .leading)
      Button("◀") { step(-1) }.buttonStyle(.plain)
      Text(value).lineLimit(1).frame(width: 244, alignment: .leading)
      Button("▶") { step(1) }.buttonStyle(.plain)
    }
  }
}

/// `--shots DIR`: draws through the same pointer path a mouse uses, captures each variant with sample Markup,
/// writes the flattened output and the Markup JSON, then quits.
@MainActor enum SelfCheck {
  static var directory: URL? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: "--shots"), i + 1 < a.count else { return nil }
    return URL(fileURLWithPath: a[i + 1], isDirectory: true)
  }

  static func run(into dir: URL) async {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let s = Store.shared
    s.setPreset(.medium)
    EditorWindow.shared.show()
    let area = NSScreen.main!.visibleFrame.size
    for v in ToolVariant.allCases {
      s.variant = v
      s.clearMarks()
      s.undoStack = []
      try? await Task.sleep(for: .milliseconds(400))
      let l = Layout(content: s.layoutContent, area: area, side: 98, below: 202)
      let map = Mapper(k: l.shot.width / s.shot.visibleSize.width, o: .zero)
      // Draw a rectangle and an arrow, then move the rectangle, as a mouse would.
      s.pick(.draw(.rect))
      gesture(s, map, from: CGPoint(x: 40, y: 40), to: CGPoint(x: 200, y: 140))
      s.pick(.draw(.arrow))
      gesture(s, map, from: CGPoint(x: 320, y: 220), to: CGPoint(x: 210, y: 150))
      if v != .B { s.pick(.select) }
      gesture(s, map, from: CGPoint(x: 40, y: 90), to: CGPoint(x: 60, y: 110))
      log("\(v.rawValue): after draw+move \(s.shot.marks.map { "\($0.kind.rawValue)@\(Int($0.bounds.minX)),\(Int($0.bounds.minY))" }) tool \(s.tool.title) undo \(s.undoStack.count)")
      s.undo()
      log("\(v.rawValue): after undo first mark at \(s.shot.marks.first.map { "\(Int($0.bounds.minX)),\(Int($0.bounds.minY))" } ?? "-")")
      s.seedSamples()
      s.selection = s.shot.marks.first { $0.kind == .arrow }?.id
      if v == .A { s.stylePopover = true }
      try? await Task.sleep(for: .milliseconds(900))
      await save(dir.appendingPathComponent("\(v.rawValue)-markup.png"))
      s.stylePopover = false
    }
    // Per-tool style: a colour set on the rectangle does not reach the arrow.
    s.selection = nil
    s.pick(.draw(.rect)); s.setInk(.blue)
    s.pick(.draw(.arrow)); let arrowInk = s.shownStyle.ink
    s.pick(.draw(.rect)); let rectInk = s.shownStyle.ink
    log("styles: rect \(rectInk.rawValue), arrow \(arrowInk.rawValue), highlighter \((s.styles[.highlighter] ?? Style()).ink.rawValue)")
    s.pick(.select)
    // Re-capture is one undo step: the chip and ⌘Z undo the same thing.
    s.setSaved(true)
    let before = s.shot.marks.count
    s.recapture()
    try? await Task.sleep(for: .milliseconds(1200))
    log("recapture: marks \(before) -> \(s.shot.marks.count), chip \(s.showUndoRecapture)")
    _ = Keys.handle(key(48, "\t"))
    log("tab on Shot: Comment focused \(EditorWindow.shared.panel?.firstResponder is NSTextView)")
    _ = Keys.handle(key(48, "\t"))
    log("tab in Comment: Comment focused \(EditorWindow.shared.panel?.firstResponder is NSTextView)")
    _ = Keys.handle(key(6, "z", .command))
    log("⌘Z: marks \(s.shot.marks.count), chip \(s.showUndoRecapture)")
    _ = Keys.handle(key(8, "c"))
    log("C key: cropping \(s.cropping)")
    // One capture per crop design, with the box pulled in so the handles sit inside the image.
    let style = s.cropStyle
    s.cropDraft = CGRect(origin: CGPoint(x: 60, y: 40), size: CGSize(width: s.shot.pointSize.width - 160, height: s.shot.pointSize.height - 100))
    for c in CropStyle.allCases {
      s.cropStyle = c
      try? await Task.sleep(for: .milliseconds(500))
      await save(dir.appendingPathComponent("crop-\(c.rawValue).png"))
    }
    s.cropStyle = style
    s.cancelCrop()
    if let img = s.flattened(), let png = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) {
      try? png.write(to: dir.appendingPathComponent("flattened.png"))
    }
    try? s.modelJSON().write(to: dir.appendingPathComponent("markup.json"), atomically: true, encoding: .utf8)
    log("self-check images in \(dir.path)")
    NSApp.terminate(nil)
  }

  static func key(_ code: UInt16, _ ch: String, _ mods: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0,
                     windowNumber: EditorWindow.shared.panel?.windowNumber ?? 0, context: nil,
                     characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!
  }

  static func gesture(_ s: Store, _ map: Mapper, from a: CGPoint, to b: CGPoint) {
    s.down(a, map: map)
    for t in stride(from: 0.1, through: 1.0, by: 0.1) {
      s.drag(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), map: map)
    }
    s.up(b, map: map)
  }

  static func save(_ url: URL) async {
    let screen = NSScreen.main!
    let vf = screen.visibleFrame
    let primaryH = NSScreen.screens[0].frame.height
    let rect = CGRect(x: vf.minX, y: primaryH - vf.maxY, width: vf.width, height: vf.height)
    do {
      let img = try await SCScreenshotManager.captureImage(in: rect)
      let png = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!
      try png.write(to: url)
    } catch {
      log("capture failed for \(url.lastPathComponent): \(error)")
    }
  }
}
