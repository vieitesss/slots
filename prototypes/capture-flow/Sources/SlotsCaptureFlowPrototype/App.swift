// PROTOTYPE: throwaway. Menu bar app shell, global hotkey, variant switcher, debug Slots window.
import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor enum Flow {
  static func capture() {
    CaptureSession.start { shot in
      guard let shot else { Store.shared.note("Capture cancelled"); return }
      Store.shared.note("Captured \(Int(shot.pointSize.width))×\(Int(shot.pointSize.height))")
      PreviewController.shared.show(shot)
    }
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
  var status: NSStatusItem!
  var switcher: KeyPanel?
  var slotsWindow: NSWindow?

  func applicationDidFinishLaunching(_ notification: Notification) {
    _ = Store.shared
    buildMainMenu()
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    status.button?.image = NSImage(systemSymbolName: "square.dashed.inset.filled", accessibilityDescription: "Slots")
    let menu = NSMenu()
    let cap = menu.addItem(withTitle: "Capture", action: #selector(capture), keyEquivalent: "2")
    cap.keyEquivalentModifierMask = [.command, .shift]
    menu.addItem(withTitle: "Slots (debug)…", action: #selector(showSlots), keyEquivalent: "")
    menu.addItem(withTitle: "Toggle Variant Switcher", action: #selector(toggleSwitcher), keyEquivalent: "")
    menu.addItem(.separator())
    menu.addItem(withTitle: "Quit Prototype", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) { item.target = self }
    status.menu = menu

    HotKey.install()
    HotKey.register(id: 1, keyCode: kVK_ANSI_2, modifiers: cmdKey | shiftKey) { Flow.capture() }

    if !CGPreflightScreenCaptureAccess() {
      log("Screen Recording not granted; requesting")
      CGRequestScreenCaptureAccess()
    }
    if SelfTest.enabled { Task { await SelfTest.run() }; return }
    toggleSwitcher()
    log("ready. ⌘⇧2 captures. variants: \(Surface.allCases.map { "\($0.rawValue)=\(Store.shared.variant($0).rawValue)" })")
  }

  @objc func capture() { Flow.capture() }

  @objc func showSlots() {
    if slotsWindow == nil {
      let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 620, height: 640), styleMask: [.titled, .closable, .resizable],
                       backing: .buffered, defer: false)
      w.title = "Slots (prototype debug view)"
      w.isReleasedWhenClosed = false
      w.contentView = NSHostingView(rootView: SlotsDebugView())
      w.center()
      slotsWindow = w
    }
    NSApp.activate()
    slotsWindow?.makeKeyAndOrderFront(nil)
  }

  @objc func toggleSwitcher() {
    if let s = switcher { s.isVisible ? s.orderOut(nil) : s.orderFrontRegardless(); return }
    let host = NSHostingView(rootView: SwitcherView(openSlots: { [weak self] in self?.showSlots() }))
    let size = host.fittingSize
    let vf = NSScreen.main!.visibleFrame
    let p = makePanel(CGRect(x: vf.minX + 12, y: vf.minY + 12, width: size.width, height: size.height))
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
    edit.addItem(withTitle: "Delete", action: #selector(NSText.delete(_:)), keyEquivalent: "")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editItem.submenu = edit
    NSApp.mainMenu = main
  }
}

/// Deliberately not Liquid Glass: this panel is scaffolding, not part of the design.
struct SwitcherView: View {
  let openSlots: () -> Void
  private var store: Store { .shared }

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text("PROTOTYPE · variant switcher").font(.system(size: 11, weight: .heavy, design: .monospaced)).foregroundStyle(.yellow)
      ForEach(Surface.allCases) { s in
        let v = store.variant(s)
        HStack(spacing: 6) {
          Text(s.title).frame(width: 58, alignment: .leading)
          Button("◀") { step(s, -1) }.buttonStyle(.plain)
          Text("\(v.rawValue)  \(s.name(v))").frame(width: 200, alignment: .leading)
          Button("▶") { step(s, 1) }.buttonStyle(.plain)
        }
      }
      Divider().overlay(.white.opacity(0.4))
      HStack(spacing: 12) {
        Button("Capture ⌘⇧2") { Flow.capture() }.buttonStyle(.plain).underline()
        Button("Slots…") { openSlots() }.buttonStyle(.plain).underline()
      }
      Text("Current: \(store.current + 1)   Shots: " + store.slots.enumerated().map { "\($0.offset + 1):\($0.element.count)" }.joined(separator: " "))
      Text("Last: \(store.lastAction)").lineLimit(1).frame(width: 300, alignment: .leading)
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
    store.setVariant(s, all[(i + d + all.count) % all.count])
  }
}

/// Not the real Slot browser: just enough to reopen saved Shots.
struct SlotsDebugView: View {
  private var store: Store { .shared }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        ForEach(0..<5, id: \.self) { i in
          VStack(alignment: .leading, spacing: 8) {
            HStack {
              Text("\(i + 1) · \(store.names[i])").font(.headline)
              if i == store.current { Text("Current Slot").font(.caption).foregroundStyle(.secondary) }
            }
            if store.slots[i].isEmpty {
              Text("Empty").foregroundStyle(.tertiary)
            } else {
              ScrollView(.horizontal) {
                HStack(spacing: 10) {
                  ForEach(store.slots[i]) { shot in
                    Button { EditorController.shared.open(shot, saved: true) } label: {
                      VStack(alignment: .leading, spacing: 4) {
                        Image(nsImage: shot.thumbnail).resizable().aspectRatio(contentMode: .fit)
                          .frame(width: 160, height: 100).background(.quaternary)
                          .clipShape(RoundedRectangle(cornerRadius: 8))
                        Text(shot.comment.isEmpty ? "No Comment" : shot.comment).font(.caption).lineLimit(1)
                          .foregroundStyle(shot.comment.isEmpty ? .tertiary : .primary)
                      }
                      .frame(width: 160)
                    }
                    .buttonStyle(.plain)
                  }
                }
              }
            }
          }
        }
      }
      .padding(20)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
