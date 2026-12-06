// PROTOTYPE: throwaway. App shell: editor panel, variant switcher, and the --shots self-check.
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

/// The editor is a transparent panel over the main screen's visible area, so each variant can place its parts freely.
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
    Store.shared.editorOpen = true
  }

  func hide() {
    panel?.orderOut(nil)
    Store.shared.editorOpen = false
  }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
  var switcher: KeyPanel?

  func applicationDidFinishLaunching(_ notification: Notification) {
    buildMainMenu()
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
    let s = Store.shared, all = Variant.allCases
    s.variant = all[(all.firstIndex(of: s.variant)! + d + all.count) % all.count]
  }

  static func step(size d: Int) {
    let s = Store.shared, all = SizePreset.allCases
    s.setPreset(all[(all.firstIndex(of: s.preset)! + d + all.count) % all.count])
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
    let l = Layout(content: store.layoutContent, area: NSScreen.main!.visibleFrame.size, side: 84, below: 190, rule: store.smallRule)
    VStack(alignment: .leading, spacing: 7) {
      Text("PROTOTYPE · editor layout").font(.system(size: 11, weight: .heavy, design: .monospaced)).foregroundStyle(.yellow)
      row("Variant", "\(store.variant.rawValue)  \(store.variant.name)") { Switcher.step(variant: $0) }
      row("Size", "\(store.preset.title)  \(Int(store.shot.pointSize.width))×\(Int(store.shot.pointSize.height)) pt") { Switcher.step(size: $0) }
      row("Shot", store.saved ? "Saved (in a Slot)" : "New (from the Preview)") { _ in store.setSaved(!store.saved) }
      row("Small", store.smallRule.name) { _ in store.smallRule = store.smallRule == .actual ? .enlarge : .actual }
      Text("Shown ≈ \(Int(l.shot.width))×\(Int(l.shot.height)) pt at \(String(format: "%.2f", l.scale))×").foregroundStyle(.white.opacity(0.7))
      Divider().overlay(.white.opacity(0.4))
      HStack(spacing: 12) {
        Button(store.editorOpen ? "Editor open" : "Open editor") { EditorWindow.shared.show() }.buttonStyle(.plain).underline()
        Button("Other region") { store.regionShift += 1; store.newShot() }.buttonStyle(.plain).underline()
      }
      HStack(spacing: 12) {
        Button("Long Comment") { store.shot.comment = Self.longComment }.buttonStyle(.plain).underline()
        Button("Clear Comment") { store.shot.comment = "" }.buttonStyle(.plain).underline()
        Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain).underline()
      }
      Text("⌥⌘←→ variant · ⌥⌘↑↓ size").foregroundStyle(.white.opacity(0.6))
      Text("Last: \(store.lastAction)").lineLimit(2).frame(width: 330, alignment: .leading)
    }
    .font(.system(size: 12, design: .monospaced))
    .foregroundStyle(.white)
    .padding(12)
    .background(.black, in: RoundedRectangle(cornerRadius: 6))
    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.yellow, lineWidth: 1))
    .fixedSize()
  }

  func row(_ title: String, _ value: String, _ step: @escaping (Int) -> Void) -> some View {
    HStack(spacing: 6) {
      Text(title).frame(width: 56, alignment: .leading)
      Button("◀") { step(-1) }.buttonStyle(.plain)
      Text(value).lineLimit(1).frame(width: 230, alignment: .leading)
      Button("▶") { step(1) }.buttonStyle(.plain)
    }
  }
}

/// `--shots DIR`: opens every variant at every size, saves screen captures of the editor, then quits.
@MainActor enum SelfCheck {
  static var directory: URL? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: "--shots"), i + 1 < a.count else { return nil }
    return URL(fileURLWithPath: a[i + 1], isDirectory: true)
  }

  static func run(into dir: URL) async {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let s = Store.shared
    s.smallRule = .enlarge
    let only = CommandLine.arguments.firstIndex(of: "--only").map { CommandLine.arguments[$0 + 1] }
    for v in Variant.allCases where only == nil || only!.uppercased().contains(v.rawValue) {
      s.variant = v
      // The first Shot after a variant switch can render stale; let the switch settle first.
      try? await Task.sleep(for: .milliseconds(400))
      let cases: [(SizePreset, Bool, Bool)] = SizePreset.allCases.map { ($0, false, false) } + [(.medium, true, false), (.small, true, true)]
      for (p, saved, recapture) in cases {
        s.saved = saved
        s.showUndoRecapture = saved
        s.shot.comment = p == .small ? SwitcherView.longComment : (p == .medium ? "Login fails with a blank error banner." : "")
        s.setPreset(p)
        EditorWindow.shared.show()
        if recapture {
          try? await Task.sleep(for: .milliseconds(600))
          s.recapture()
          try? await Task.sleep(for: .milliseconds(900))
        }
        try? await Task.sleep(for: .milliseconds(900))
        let name = "\(v.rawValue)-\(p.rawValue)\(saved ? "-saved" : "")\(recapture ? "-recaptured" : "").png"
        log("\(name): shot \(s.shot.pointSize) preset \(s.preset)")
        await save(dir.appendingPathComponent(name))
      }
    }
    log("self-check images in \(dir.path)")
    NSApp.terminate(nil)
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
