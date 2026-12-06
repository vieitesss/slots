// PROTOTYPE: throwaway. Menu bar icon, hotkeys, and the variant switcher.
import AppKit
import Carbon.HIToolbox
import SwiftUI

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
  static var shared: AppDelegate!
  var status: NSStatusItem!
  var switcher: KeyPanel?

  func applicationDidFinishLaunching(_ notification: Notification) {
    AppDelegate.shared = self
    _ = Store.shared
    buildMainMenu()
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    status.button?.target = self
    status.button?.action = #selector(iconClicked)
    status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    observeIcon()

    HotKey.install()
    HotKey.register(id: 1, keyCode: kVK_ANSI_1, modifiers: cmdKey | shiftKey) { [weak self] in self?.openSlots() }
    HotKey.register(id: 2, keyCode: kVK_ANSI_2, modifiers: cmdKey | shiftKey) { Flow.capture() }

    if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
    toggleSwitcher()
    if CommandLine.arguments.contains("--open") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.openSlots() }
    }
    log("ready. variant \(Store.shared.variant.rawValue). ⌘⇧1 opens Slots, ⌘⇧2 captures.")
  }

  func observeIcon() {
    withObservationTracking { updateIcon() } onChange: {
      DispatchQueue.main.async { MainActor.assumeIsolated { self.observeIcon() } }
    }
  }

  func updateIcon() {
    let n = Store.shared.current + 1
    let name = Store.shared.iconShowsNumber ? "\(n).square" : "square.stack"
    status.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "Slots")
  }

  var iconButton: NSStatusBarButton { status.button! }

  @objc func iconClicked() {
    let right = NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true
    if right && Store.shared.variant != .C { showUtilityMenu(); return }
    switch Store.shared.variant {
    case .A: MenuBarPanel.shared.toggle()
    case .B: Shelf.shared.toggle()
    case .C: NativeMenu.shared.show()
    case .D: Palette.shared.toggle()
    }
  }

  /// Stand-in for the user-recorded shortcut that opens Slots.
  func openSlots() {
    switch Store.shared.variant {
    case .A: MenuBarPanel.shared.toggle()
    case .B: Shelf.shared.toggle()
    case .C: SlotsWindow.shared.show()
    case .D: Palette.shared.toggle()
    }
  }

  func showUtilityMenu() {
    let menu = NSMenu()
    menu.addItem(withTitle: "Capture", action: #selector(capture), keyEquivalent: "2").keyEquivalentModifierMask = [.command, .shift]
    menu.addItem(.separator())
    menu.addItem(withTitle: "Quit Prototype", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    menu.items.first?.target = self
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: iconButton.bounds.height + 6), in: iconButton)
  }

  @objc func capture() { Flow.capture() }

  func closeAllBrowsers() {
    MenuBarPanel.shared.close()
    Shelf.shared.close()
    SlotsWindow.shared.close()
    Palette.shared.close()
  }

  func toggleSwitcher() {
    if let s = switcher { s.isVisible ? s.orderOut(nil) : s.orderFrontRegardless(); return }
    let host = NSHostingView(rootView: SwitcherView())
    let size = host.fittingSize
    let vf = NSScreen.main!.visibleFrame
    let p = makePanel(CGRect(x: vf.minX + 12, y: vf.minY + 12, width: size.width, height: size.height))
    p.level = .statusBar
    p.isMovableByWindowBackground = true
    p.contentView = host
    host.autoresizingMask = [.width, .height]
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
  private var store: Store { .shared }

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text("PROTOTYPE · Slot browser").font(.system(size: 11, weight: .heavy, design: .monospaced)).foregroundStyle(.yellow)
      HStack(spacing: 6) {
        Button("◀") { step(-1) }.buttonStyle(.plain)
        Text("\(store.variant.rawValue)  \(store.variant.name)").frame(width: 210, alignment: .leading)
        Button("▶") { step(1) }.buttonStyle(.plain)
      }
      Toggle("Viewing a Slot makes it Current", isOn: Bindable(store).viewingSetsCurrent).toggleStyle(.checkbox)
      Toggle("Icon shows Current Slot number", isOn: Bindable(store).iconShowsNumber).toggleStyle(.checkbox)
      Divider().overlay(.white.opacity(0.4))
      HStack(spacing: 12) {
        Button("Open Slots ⌘⇧1") { AppDelegate.shared.openSlots() }.buttonStyle(.plain).underline()
        Button("Capture ⌘⇧2") { Flow.capture() }.buttonStyle(.plain).underline()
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

  func step(_ d: Int) {
    AppDelegate.shared.closeAllBrowsers()
    let all = Variant.allCases
    let i = all.firstIndex(of: store.variant)!
    store.variant = all[(i + d + all.count) % all.count]
    store.note("Variant \(store.variant.rawValue): \(store.variant.name)")
  }
}
