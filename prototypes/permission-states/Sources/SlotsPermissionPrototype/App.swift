// PROTOTYPE: throwaway. Menu bar icon with its warning mark, the flows, and the scaffold panel.
import AppKit
import SwiftUI

@MainActor enum Flow {
  /// Capture: a crosshair when permission is there, the missing-permission panel when it isn't.
  static func capture() {
    if Store.shared.granted {
      Toast.show("Permission granted: the capture crosshair would start here")
    } else {
      MissingPanel.shared.show()
    }
  }

  /// Opens System Settings at the permission's list, in front, and puts the drag bar next to it.
  /// The window is centred only when Slots already has Accessibility.
  static func startGrant(_ p: Permission = .screenRecording) {
    let store = Store.shared
    MissingPanel.shared.close()
    if store.isOn(p) { Toast.show("\(p.title) is already on"); return }
    store.grantFor = p
    store.barState = .waiting
    SettingsWindow.open(p, centre: store.axGranted) { DragBar.shared.show() }
  }

  /// The simulated grant of whatever the drag bar is for.
  static func grant() {
    let store = Store.shared
    let p = store.grantFor
    guard !store.isOn(p) else { return }
    if p == .accessibility { store.axGranted = true } else { store.granted = true }
    store.barState = .granted
    store.note("\(p.title) granted")
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
      if store.isOn(p) { DragBar.shared.close(); Welcome.shared.front() }
    }
  }

  static func revoke() {
    Store.shared.granted = false
    Store.shared.barState = .waiting
    Store.shared.note("Screen Recording revoked")
  }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
  static var shared: AppDelegate!
  var status: NSStatusItem!
  var scaffold: GlassPanel?

  func applicationDidFinishLaunching(_ notification: Notification) {
    AppDelegate.shared = self
    let store = Store.shared
    let args = CommandLine.arguments
    for s in Surface.allCases {
      let flag = "--" + (s == .welcome ? "welcome" : s == .bar ? "bar" : s == .mark ? "mark" : "panel")
      if let i = args.firstIndex(of: flag), i + 1 < args.count, let v = Variant(rawValue: args[i + 1]) { store.variants[s] = v }
    }
    if args.contains("--granted") { store.granted = true }
    if args.contains("--ax") { store.axGranted = true }
    if let i = args.firstIndex(of: "--step"), i + 1 < args.count, let n = Int(args[i + 1]) { store.firstStep = min(max(n - 1, 0), 2) }
    buildMainMenu()
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    status.button?.target = self
    status.button?.action = #selector(iconClicked)
    status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    observeIcon()
    Hotkeys.registerAll()
    showScaffold()
    if !args.contains("--no-welcome") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Welcome.shared.show() }
    }
    if args.contains("--drag-flow") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Flow.startGrant() }
    }
    store.note("ready. ⌘⇧2 captures. Welcome opens on launch.")
  }

  // MARK: Menu bar icon

  func observeIcon() {
    withObservationTracking { updateIcon() } onChange: {
      DispatchQueue.main.async { MainActor.assumeIsolated { self.observeIcon() } }
    }
  }

  func updateIcon() {
    let store = Store.shared
    status.button?.image = MenuBarIcon.image(slot: store.current, warning: !store.granted, variant: store.variant(.mark))
    status.button?.imagePosition = .imageOnly
  }

  var iconFrame: CGRect {
    guard let b = status.button, let w = b.window else { return .zero }
    return w.convertToScreen(b.convert(b.bounds, to: nil))
  }

  @objc func iconClicked() {
    let right = NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true
    if right { showUtilityMenu(); return }
    Toast.show("Left click opens the palette (not part of this prototype)")
  }

  func showUtilityMenu() {
    let store = Store.shared
    let menu = NSMenu()
    let cap = menu.addItem(withTitle: "Capture", action: #selector(capture), keyEquivalent: "")
    if let c = store.capture {
      cap.title = "Capture    \(c.display)"
    }
    cap.target = self
    menu.addItem(withTitle: "Open Slots", action: nil, keyEquivalent: "")
    menu.addItem(.separator())
    if !store.granted {
      let g = menu.addItem(withTitle: "Allow Screen Recording…", action: #selector(grant), keyEquivalent: "")
      g.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
      g.target = self
      menu.addItem(.separator())
    }
    menu.addItem(withTitle: "Settings…", action: nil, keyEquivalent: ",")
    menu.addItem(withTitle: "Quit Prototype", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: status.button!.bounds.height + 6), in: status.button)
  }

  @objc func capture() { Flow.capture() }
  @objc func grant() { Flow.startGrant() }

  /// A short glow on the icon after the welcome window lands in it.
  func pulseIcon() {
    guard let layer = status.button?.layer else { return }
    let a = CABasicAnimation(keyPath: "transform.scale")
    a.fromValue = 1.35
    a.toValue = 1
    a.duration = 0.35
    a.timingFunction = CAMediaTimingFunction(name: .easeOut)
    layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
    layer.position = CGPoint(x: layer.frame.midX, y: layer.frame.midY)
    layer.add(a, forKey: "pulse")
    status.button?.highlight(true)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.status.button?.highlight(false) }
  }

  // MARK: Scaffold

  func showScaffold() {
    let p = makePanel(keyable: false)
    p.level = .statusBar
    p.isMovableByWindowBackground = true
    let size = host(ScaffoldView(), in: p)
    let vf = NSScreen.main!.visibleFrame
    p.setFrame(CGRect(x: vf.minX + 12, y: vf.minY + 12, width: size.width, height: size.height), display: true)
    p.orderFrontRegardless()
    scaffold = p
  }

  func buildMainMenu() {
    let main = NSMenu()
    let appItem = NSMenuItem()
    main.addItem(appItem)
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    NSApp.mainMenu = main
  }
}

// MARK: - Menu bar icon with the warning mark

@MainActor enum MenuBarIcon {
  static func image(slot: Int, warning: Bool, variant: Variant) -> NSImage {
    let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
    let base = NSImage(systemSymbolName: "\(slot).square", accessibilityDescription: "Slots")!.withSymbolConfiguration(config)!
    guard warning else { base.isTemplate = true; return base }
    switch variant {
    case .A: return dot(base)
    case .B: return notch(base)
    case .C: return trailing(base)
    }
  }

  /// A: the number stays system-tinted; a small orange dot sits on its top-right corner. Not a template image.
  static func dot(_ base: NSImage) -> NSImage {
    let size = CGSize(width: base.size.width + 3, height: base.size.height + 2)
    let img = NSImage(size: size, flipped: false) { rect in
      let symRect = CGRect(x: 0, y: 0, width: base.size.width, height: base.size.height)
      base.draw(in: symRect)
      NSColor.labelColor.set()
      symRect.fill(using: .sourceAtop)
      let d: CGFloat = 7.5
      let c = CGRect(x: rect.maxX - d, y: rect.maxY - d, width: d, height: d)
      NSGraphicsContext.current?.compositingOperation = .clear
      NSBezierPath(ovalIn: c.insetBy(dx: -1.5, dy: -1.5)).fill()
      NSGraphicsContext.current?.compositingOperation = .sourceOver
      NSColor.systemOrange.set()
      NSBezierPath(ovalIn: c).fill()
      return true
    }
    img.isTemplate = false
    return img
  }

  /// B: a template image. A notch is cut out of the top-right corner, holding a tiny "!" badge. Tints like every other menu bar icon.
  static func notch(_ base: NSImage) -> NSImage {
    let size = CGSize(width: base.size.width + 4, height: base.size.height + 3)
    let img = NSImage(size: size, flipped: false) { rect in
      base.draw(in: CGRect(x: 0, y: 0, width: base.size.width, height: base.size.height))
      let d: CGFloat = 9
      let c = CGRect(x: rect.maxX - d, y: rect.maxY - d, width: d, height: d)
      NSGraphicsContext.current?.compositingOperation = .clear
      NSBezierPath(ovalIn: c.insetBy(dx: -1.5, dy: -1.5)).fill()
      NSGraphicsContext.current?.compositingOperation = .sourceOver
      NSColor.black.set()
      NSBezierPath(ovalIn: c).fill()
      NSGraphicsContext.current?.compositingOperation = .clear
      NSBezierPath(rect: CGRect(x: c.midX - 0.75, y: c.minY + 3.6, width: 1.5, height: 3.6)).fill()
      NSBezierPath(rect: CGRect(x: c.midX - 0.75, y: c.minY + 1.6, width: 1.5, height: 1.3)).fill()
      return true
    }
    img.isTemplate = true
    return img
  }

  /// C: a template image. The number, then a small triangle beside it; the item gets wider.
  static func trailing(_ base: NSImage) -> NSImage {
    let tri = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)!
      .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))!
    let gap: CGFloat = 3
    let size = CGSize(width: base.size.width + gap + tri.size.width, height: base.size.height)
    let img = NSImage(size: size, flipped: false) { _ in
      base.draw(in: CGRect(x: 0, y: 0, width: base.size.width, height: base.size.height))
      tri.draw(in: CGRect(x: base.size.width + gap, y: (size.height - tri.size.height) / 2, width: tri.size.width, height: tri.size.height))
      return true
    }
    img.isTemplate = true
    return img
  }
}

// MARK: - Scaffold (deliberately not Liquid Glass: it is not part of the design)

struct ScaffoldView: View {
  private var store: Store { .shared }

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text("PROTOTYPE · Permission states").font(.system(size: 11, weight: .heavy, design: .monospaced)).foregroundStyle(.yellow)
      ForEach(Surface.allCases, id: \.self) { s in
        HStack(spacing: 6) {
          Text(s.rawValue).frame(width: 104, alignment: .leading).foregroundStyle(.white.opacity(0.7))
          Button("◀") { step(s, -1) }.buttonStyle(.plain)
          Text("\(store.variant(s).rawValue) \(s.name(store.variant(s)))").frame(width: 150, alignment: .leading)
          Button("▶") { step(s, 1) }.buttonStyle(.plain)
        }
      }
      Divider().overlay(.white.opacity(0.4))
      HStack(spacing: 12) {
        Button("Welcome") { Welcome.shared.show() }.buttonStyle(.plain).underline()
        Button("Capture ⌘⇧2") { Flow.capture() }.buttonStyle(.plain).underline()
        Button("Drag flow") { Flow.startGrant() }.buttonStyle(.plain).underline()
      }
      HStack(spacing: 12) {
        Button(store.granted ? "Revoke" : "Grant now") {
          if store.granted { Flow.revoke() } else { store.grantFor = .screenRecording; Flow.grant() }
        }.buttonStyle(.plain).underline()
        Button("AX: \(store.axGranted ? "on" : "off")") { store.axGranted.toggle() }.buttonStyle(.plain).underline()
        Button("Drop \(store.dropTakes ? "takes" : "stalls")") { store.dropTakes.toggle() }.buttonStyle(.plain).underline()
        Button("Slot \(store.current) ▸") { store.current = store.current % 5 + 1 }.buttonStyle(.plain).underline()
      }
      HStack(spacing: 12) {
        Button("⌘⇧2 held: \(store.captureDefaultHeld ? "yes" : "no")") {
          store.captureDefaultHeld.toggle(); Hotkeys.registerAll()
        }.buttonStyle(.plain).underline()
        Button("⌘⇧1 held: \(store.paletteDefaultHeld ? "yes" : "no")") {
          store.paletteDefaultHeld.toggle(); Hotkeys.registerAll()
        }.buttonStyle(.plain).underline()
      }
      Text("Screen Rec: \(store.granted ? "on" : "off")   AX: \(store.axGranted ? "on" : "off")   Bar: \(store.barUp ? "\(store.barState.rawValue) (\(store.grantFor == .accessibility ? "AX" : "SR"))" : "closed")")
      Text("Capture: \(store.capture?.display ?? "–") \(store.captureRegistered ? "ok" : "NOT registered")   Palette: \(store.palette?.display ?? "–") \(store.paletteRegistered ? "ok" : "not registered")")
      Text("Last: \(store.lastAction)").lineLimit(1).frame(width: 380, alignment: .leading)
    }
    .font(.system(size: 12, design: .monospaced))
    .foregroundStyle(.white)
    .padding(12)
    .background(.black, in: RoundedRectangle(cornerRadius: 6))
    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.yellow, lineWidth: 1))
    .fixedSize()
  }

  func step(_ s: Surface, _ d: Int) {
    let all = Variant.allCases
    let i = all.firstIndex(of: store.variant(s))!
    store.variants[s] = all[(i + d + all.count) % all.count]
    store.note("\(s.rawValue) \(store.variant(s).rawValue): \(s.name(store.variant(s)))")
    switch s {
    case .welcome: if Welcome.shared.isOpen { Welcome.shared.show() }
    case .bar: if store.barUp { DragBar.shared.rebuild() }
    case .panel: if MissingPanel.shared.isOpen { MissingPanel.shared.show() }
    case .mark: break
    }
  }
}
