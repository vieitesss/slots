// PROTOTYPE: throwaway. Menu bar app shell, global hotkeys, demo captures, and the motion switcher.
import AppKit
import Carbon.HIToolbox
import SwiftUI

final class KeyPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

@MainActor func makePanel(_ rect: NSRect) -> KeyPanel {
  let p = KeyPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  p.isOpaque = false
  p.backgroundColor = .clear
  p.hasShadow = false
  p.animationBehavior = .none
  p.isFloatingPanel = true
  p.hidesOnDeactivate = false
  p.isReleasedWhenClosed = false
  p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
  return p
}

@MainActor enum Flow {
  static var stage: Stage { .shared }

  static func capture() {
    CaptureSession.start { shot in
      guard let shot else { stage.note("Capture cancelled"); return }
      stage.captured(shot)
    }
  }

  static let demoSizes: [(String, CGSize?)] = [
    ("tiny", CGSize(width: 96, height: 64)), ("small", CGSize(width: 340, height: 190)),
    ("medium", CGSize(width: 900, height: 560)), ("wide", CGSize(width: 1400, height: 300)), ("full screen", nil),
  ]
  static var demoIndex = 0

  /// A real capture of a random spot, without the crosshair, so the motion can be judged again and again.
  static func demo() {
    let screen = NSScreen.main!
    let (name, size) = demoSizes[demoIndex % demoSizes.count]
    demoIndex += 1
    let vf = screen.visibleFrame
    var r = screen.frame
    if let size {
      let w = min(size.width, vf.width - 40), h = min(size.height, vf.height - 40)
      r = CGRect(x: vf.minX + 20 + .random(in: 0...(vf.width - 40 - w)), y: vf.minY + 20 + .random(in: 0...(vf.height - 40 - h)),
                 width: w, height: h).integral
    }
    stage.note("Demo capture: \(name)")
    Task {
      let img = (try? await Grab.region(r, on: screen)) ?? Grab.fake(r.size, scale: screen.backingScaleFactor)
      stage.captured(Shot(image: img, scale: screen.backingScaleFactor, origin: r, screen: screen))
    }
  }

  static func replay() {
    guard let last = stage.lastShot else { demo(); return }
    stage.captured(last.copy())
  }

  static func open() { stage.openEditor() }

  /// Capture, look at the Preview, open the editor, type a Comment, Done. Paced by the speed setting.
  static func play() {
    Task {
      demo()
      guard await wait(for: .preview) else { return }
      await pause(0.9)
      stage.openEditor()
      guard await wait(for: .editor) else { return }
      await pause(0.6)
      for c in "Login button overlaps the footer" {
        stage.shot?.comment.append(c)
        try? await Task.sleep(for: .milliseconds(25))
      }
      await pause(1)
      stage.leave(.file(stage.destination), how: "Done")
    }
  }

  static func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s / stage.speed)) }

  static func wait(for phase: Stage.Phase) async -> Bool {
    for _ in 0..<500 {
      if stage.phase == phase { return true }
      try? await Task.sleep(for: .milliseconds(20))
    }
    return false
  }

  static func stepMotion(_ d: Int) {
    let all = Motion.allCases
    stage.motion = all[(all.firstIndex(of: stage.motion)! + d + all.count) % all.count]
    stage.note("Motion \(stage.motion.rawValue): \(stage.motion.name)")
  }

  static func stepSpeed(_ d: Int) {
    let all = Stage.speeds
    let i = all.firstIndex(of: stage.speed) ?? 2
    stage.speed = all[max(0, min(all.count - 1, i + d))]
    stage.note("Speed \(stage.speed)×")
  }
}

@MainActor enum HotKey {
  static var handlers: [UInt32: () -> Void] = [:]

  static func install() {
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
      var hk = EventHotKeyID()
      GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                        MemoryLayout<EventHotKeyID>.size, nil, &hk)
      let id = hk.id
      DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.handlers[id]?() } }
      return noErr
    }, 1, &spec, nil, nil)
  }

  static func register(id: UInt32, keyCode: Int, modifiers: Int, _ handler: @escaping () -> Void) {
    var ref: EventHotKeyRef?
    let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: OSType(0x534C_4F54), id: id),
                                     GetApplicationEventTarget(), 0, &ref)
    if status != noErr { log("hotkey register failed: \(status)") }
    handlers[id] = handler
  }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
  static var shared: AppDelegate?
  var status: NSStatusItem!
  var switcher: KeyPanel?
  static let icon = "square.dashed.inset.filled"

  func applicationDidFinishLaunching(_ notification: Notification) {
    AppDelegate.shared = self
    buildMainMenu()
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    status.button?.image = NSImage(systemSymbolName: Self.icon, accessibilityDescription: "Slots")
    status.button?.imagePosition = .imageLeading
    updateTitle()
    let menu = NSMenu()
    menu.addItem(withTitle: "Capture", action: #selector(capture), keyEquivalent: "2").keyEquivalentModifierMask = [.command, .shift]
    menu.addItem(withTitle: "Demo Capture", action: #selector(demo), keyEquivalent: "")
    menu.addItem(withTitle: "Play Whole Flow", action: #selector(play), keyEquivalent: "")
    menu.addItem(withTitle: "Toggle Motion Switcher", action: #selector(toggleSwitcher), keyEquivalent: "")
    menu.addItem(.separator())
    menu.addItem(withTitle: "Quit Prototype", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) { item.target = self }
    status.menu = menu

    HotKey.install()
    let ao = optionKey | cmdKey
    HotKey.register(id: 1, keyCode: kVK_ANSI_2, modifiers: cmdKey | shiftKey) { Flow.capture() }
    HotKey.register(id: 2, keyCode: kVK_LeftArrow, modifiers: ao) { Flow.stepMotion(-1) }
    HotKey.register(id: 3, keyCode: kVK_RightArrow, modifiers: ao) { Flow.stepMotion(1) }
    HotKey.register(id: 4, keyCode: kVK_DownArrow, modifiers: ao) { Flow.stepSpeed(-1) }
    HotKey.register(id: 5, keyCode: kVK_UpArrow, modifiers: ao) { Flow.stepSpeed(1) }
    HotKey.register(id: 6, keyCode: kVK_ANSI_R, modifiers: ao) { Flow.replay() }
    HotKey.register(id: 7, keyCode: kVK_ANSI_P, modifiers: ao) { Flow.play() }
    HotKey.register(id: 8, keyCode: kVK_ANSI_D, modifiers: ao) { Flow.demo() }
    HotKey.register(id: 9, keyCode: kVK_ANSI_O, modifiers: ao) { Flow.open() }

    if !CGPreflightScreenCaptureAccess() {
      log("Screen Recording not granted; requesting. Demo captures fall back to a drawn image.")
      CGRequestScreenCaptureAccess()
    }
    toggleSwitcher()
    if CommandLine.arguments.contains("--play") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { Flow.play() } }
    log("ready. motion=\(Stage.shared.motion.rawValue) speed=\(Stage.shared.speed)")
  }

  @objc func capture() { Flow.capture() }
  @objc func demo() { Flow.demo() }
  @objc func play() { Flow.play() }

  func updateTitle() { status.button?.title = " \(Stage.shared.current + 1)" }

  /// The icon answers the Shot's arrival: a brief tray glyph, then the Current Slot number.
  func bumpIcon() {
    updateTitle()
    status.button?.image = NSImage(systemSymbolName: "tray.and.arrow.down.fill", accessibilityDescription: "Filed")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
      self?.status.button?.image = NSImage(systemSymbolName: Self.icon, accessibilityDescription: "Slots")
    }
  }

  @objc func toggleSwitcher() {
    if let s = switcher { s.isVisible ? s.orderOut(nil) : s.orderFrontRegardless(); return }
    let host = NSHostingView(rootView: SwitcherView())
    let size = host.fittingSize
    let vf = NSScreen.main!.visibleFrame
    let p = makePanel(CGRect(x: vf.minX + 12, y: vf.minY + 12, width: size.width, height: size.height))
    p.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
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

/// Deliberately not Liquid Glass: this panel is scaffolding, not part of the design.
struct SwitcherView: View {
  private var stage: Stage { .shared }

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text("PROTOTYPE · Shot motion").font(.system(size: 11, weight: .heavy, design: .monospaced)).foregroundStyle(.yellow)
      HStack(spacing: 6) {
        Text("Motion").frame(width: 52, alignment: .leading)
        Button("◀") { Flow.stepMotion(-1) }.buttonStyle(.plain)
        Text("\(stage.motion.rawValue)  \(stage.motion.name)").frame(width: 260, alignment: .leading)
        Button("▶") { Flow.stepMotion(1) }.buttonStyle(.plain)
      }
      HStack(spacing: 6) {
        Text("Speed").frame(width: 52, alignment: .leading)
        Button("◀") { Flow.stepSpeed(-1) }.buttonStyle(.plain)
        Text("\(stage.speed, format: .number)×   (0.2× to study a curve)").frame(width: 260, alignment: .leading)
        Button("▶") { Flow.stepSpeed(1) }.buttonStyle(.plain)
      }
      Divider().overlay(.white.opacity(0.4))
      HStack(spacing: 12) {
        Button("Capture ⌘⇧2") { Flow.capture() }
        Button("Demo ⌥⌘D") { Flow.demo() }
        Button("Replay ⌥⌘R") { Flow.replay() }
      }
      .buttonStyle(.plain).underline()
      HStack(spacing: 12) {
        Button("Open editor ⌥⌘O") { Flow.open() }
        Button("Play whole flow ⌥⌘P") { Flow.play() }
        Button("Quit") { NSApp.terminate(nil) }
      }
      .buttonStyle(.plain).underline()
      Text("⌥⌘←/→ motion   ⌥⌘↑/↓ speed").foregroundStyle(.white.opacity(0.6))
      Divider().overlay(.white.opacity(0.4))
      Text("Phase: \(stage.phase.rawValue)   Current Slot: \(stage.current + 1)")
      Text("Filed: " + stage.slots.enumerated().map { "\($0.offset + 1):\($0.element)" }.joined(separator: " "))
      Text("Last: \(stage.lastAction)").lineLimit(1)
      ForEach(stage.timings, id: \.self) { Text($0).foregroundStyle(.white.opacity(0.7)) }
    }
    .font(.system(size: 12, design: .monospaced))
    .foregroundStyle(.white)
    .frame(width: 370, height: 290, alignment: .topLeading)
    .padding(12)
    .background(.black, in: RoundedRectangle(cornerRadius: 6))
    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.yellow, lineWidth: 1))
  }
}
