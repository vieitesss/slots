// PROTOTYPE: throwaway. In-memory state, variants, and small shared pieces. Nothing persists.
import AppKit
import Carbon.HIToolbox
import SwiftUI

enum Variant: String, CaseIterable { case A, B, C }

enum Surface: String, CaseIterable {
  case welcome = "Welcome", bar = "Drag bar", mark = "Warning mark", panel = "Capture panel"

  func name(_ v: Variant) -> String {
    switch (self, v) {
    case (.welcome, .A): "Paged card"
    case (.welcome, .B): "Sidebar steps"
    case (.welcome, .C): "Hangs from icon"
    case (.bar, .A): "Strip under window"
    case (.bar, .B): "Side tab"
    case (.bar, .C): "Chip over list"
    case (.mark, .A): "Orange dot"
    case (.mark, .B): "Template notch"
    case (.mark, .C): "Trailing triangle"
    case (.panel, .A): "Centre HUD"
    case (.panel, .B): "Hangs from icon"
    case (.panel, .C): "Cursor toast"
    }
  }
}

enum BarState: String { case waiting, checking, stalled, granted }

/// The two permissions Slots asks for. Screen Recording is required to Capture. Accessibility is optional:
/// with it, Slots brings System Settings to the front, centred, for every later grant.
enum Permission {
  case accessibility, screenRecording
  var title: String { self == .accessibility ? "Accessibility" : "Screen Recording" }
  var symbol: String { self == .accessibility ? "accessibility" : "rectangle.dashed.badge.record" }
  var anchor: String { self == .accessibility ? "Privacy_Accessibility" : "Privacy_ScreenCapture" }
}

struct Shortcut: Equatable {
  var keyCode: Int
  var modifiers: NSEvent.ModifierFlags

  static let capture = Shortcut(keyCode: kVK_ANSI_2, modifiers: [.command, .shift])
  static let palette = Shortcut(keyCode: kVK_ANSI_1, modifiers: [.command, .shift])

  var display: String {
    var s = ""
    if modifiers.contains(.control) { s += "⌃" }
    if modifiers.contains(.option) { s += "⌥" }
    if modifiers.contains(.shift) { s += "⇧" }
    if modifiers.contains(.command) { s += "⌘" }
    return s + Shortcut.keyName(keyCode)
  }

  var carbonModifiers: Int {
    var m = 0
    if modifiers.contains(.command) { m |= cmdKey }
    if modifiers.contains(.shift) { m |= shiftKey }
    if modifiers.contains(.option) { m |= optionKey }
    if modifiers.contains(.control) { m |= controlKey }
    return m
  }

  static let fKeys: [Int: String] = [
    kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
    kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
  ]

  static func keyName(_ code: Int) -> String {
    if let f = fKeys[code] { return f }
    switch code {
    case kVK_Space: return "Space"
    case kVK_Return: return "↩"
    case kVK_Tab: return "⇥"
    case kVK_LeftArrow: return "←"
    case kVK_RightArrow: return "→"
    case kVK_UpArrow: return "↑"
    case kVK_DownArrow: return "↓"
    default: break
    }
    let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
    guard let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return "#\(code)" }
    let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
    var dead: UInt32 = 0
    var chars = [UniChar](repeating: 0, count: 4)
    var len = 0
    data.withUnsafeBytes { raw in
      let layout = raw.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self)
      UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                     OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
    }
    return String(utf16CodeUnits: chars, count: len).uppercased()
  }

  /// A few shortcuts macOS owns. The real app would ask the system (`CopySymbolicHotKeys`).
  static let system: [Shortcut] = [
    Shortcut(keyCode: kVK_ANSI_3, modifiers: [.command, .shift]),
    Shortcut(keyCode: kVK_ANSI_4, modifiers: [.command, .shift]),
    Shortcut(keyCode: kVK_ANSI_5, modifiers: [.command, .shift]),
    Shortcut(keyCode: kVK_Space, modifiers: [.command]),
    Shortcut(keyCode: kVK_Tab, modifiers: [.command]),
    Shortcut(keyCode: kVK_ANSI_Q, modifiers: [.command]),
    Shortcut(keyCode: kVK_ANSI_W, modifiers: [.command]),
    Shortcut(keyCode: kVK_ANSI_H, modifiers: [.command]),
    Shortcut(keyCode: kVK_Space, modifiers: [.control]),
  ]
}

enum HotkeyID: UInt32 { case capture = 1, palette = 2 }

@MainActor @Observable final class Store {
  static let shared = Store()

  var variants: [Surface: Variant] = [.welcome: .A, .bar: .A, .mark: .A, .panel: .A]
  /// Screen Recording, simulated.
  var granted = false
  /// Accessibility, simulated. Slots centres System Settings only when this is on (and the process really has it).
  var axGranted = false
  /// The permission the open drag bar is for.
  var grantFor: Permission = .screenRecording
  var barState: BarState = .waiting
  var barUp = false
  var dropTakes = true
  var current = 1
  /// The Welcome window's current step, and whether the last move went forward (for the slide direction).
  var welcomeStep = 0
  var welcomeForward = true
  /// Scaffold only: `--step N` opens the Welcome window on step N (1-based) for screenshots.
  var firstStep = 0
  var openAtLogin = true

  var capture: Shortcut? = .capture
  var palette: Shortcut? = .palette
  /// Scaffolding: pretend another app holds the default binding.
  var captureDefaultHeld = false
  var paletteDefaultHeld = false
  var captureRegistered = true
  var paletteRegistered = true

  var lastAction = "–"

  func variant(_ s: Surface) -> Variant { variants[s] ?? .A }
  func isOn(_ p: Permission) -> Bool { p == .accessibility ? axGranted : granted }

  func note(_ s: String) {
    lastAction = s
    print("[proto] \(s)")
  }

  func registered(_ id: HotkeyID) -> Bool { id == .capture ? captureRegistered : paletteRegistered }
  func binding(_ id: HotkeyID) -> Shortcut? { id == .capture ? capture : palette }

  func setBinding(_ id: HotkeyID, _ s: Shortcut?) {
    if id == .capture { capture = s } else { palette = s }
    Hotkeys.registerAll()
  }

  /// Done in the welcome window waits for a Capture binding that registered.
  var captureWorks: Bool { capture != nil && captureRegistered }
}

/// Carbon global hotkeys. A default "held by another app" is simulated from the scaffold.
@MainActor enum Hotkeys {
  static var refs: [UInt32: EventHotKeyRef] = [:]
  static var installed = false

  static func registerAll() {
    if !installed {
      installed = true
      var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
        var hk = EventHotKeyID()
        GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                          MemoryLayout<EventHotKeyID>.size, nil, &hk)
        let id = hk.id
        DispatchQueue.main.async { MainActor.assumeIsolated { Hotkeys.fire(id) } }
        return noErr
      }, 1, &spec, nil, nil)
    }
    refs.values.forEach { UnregisterEventHotKey($0) }
    refs = [:]
    let store = Store.shared
    store.captureRegistered = register(.capture, store.capture, heldDefault: store.captureDefaultHeld ? .capture : nil)
    store.paletteRegistered = register(.palette, store.palette, heldDefault: store.paletteDefaultHeld ? .palette : nil)
  }

  private static func register(_ id: HotkeyID, _ s: Shortcut?, heldDefault: Shortcut?) -> Bool {
    guard let s else { return false }
    if s == heldDefault { return false }
    var ref: EventHotKeyRef?
    let status = RegisterEventHotKey(UInt32(s.keyCode), UInt32(s.carbonModifiers),
                                     EventHotKeyID(signature: OSType(0x534C_5450), id: id.rawValue),
                                     GetApplicationEventTarget(), 0, &ref)
    guard status == noErr, let ref else { return false }
    refs[id.rawValue] = ref
    return true
  }

  static func fire(_ id: UInt32) {
    switch HotkeyID(rawValue: id) {
    case .capture: Flow.capture()
    case .palette: Toast.show("Palette would open here (not part of this prototype)")
    case nil: break
    }
  }
}

/// Borderless, transparent panel that can take keys when asked to.
final class GlassPanel: NSPanel {
  var keyable = false
  override var canBecomeKey: Bool { keyable }
  override var canBecomeMain: Bool { false }
}

@MainActor func makePanel(keyable: Bool, nonactivating: Bool = true) -> GlassPanel {
  var mask: NSWindow.StyleMask = [.borderless, .fullSizeContentView]
  if nonactivating { mask.insert(.nonactivatingPanel) }
  let p = GlassPanel(contentRect: .zero, styleMask: mask, backing: .buffered, defer: false)
  p.keyable = keyable
  p.isOpaque = false
  p.backgroundColor = .clear
  p.hasShadow = false
  p.level = .floating
  p.hidesOnDeactivate = false
  p.isReleasedWhenClosed = false
  p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
  return p
}

@MainActor func host<V: View>(_ view: V, in panel: NSPanel) -> CGSize {
  let h = NSHostingView(rootView: view)
  h.sizingOptions = [.intrinsicContentSize]
  panel.contentView = h
  return h.fittingSize
}

/// The app icon is still open in "What should the app icon look like?". This is a stand-in.
struct PlaceholderAppIcon: View {
  var size: CGFloat = 64

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
        .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.55, blue: 1), Color(red: 0.2, green: 0.3, blue: 0.85)],
                             startPoint: .top, endPoint: .bottom))
      VStack(spacing: size * 0.05) {
        ForEach(0..<3, id: \.self) { i in
          RoundedRectangle(cornerRadius: size * 0.05)
            .fill(.white.opacity(1 - Double(i) * 0.28))
            .frame(width: size * (0.56 - CGFloat(i) * 0.08), height: size * 0.13)
        }
      }
    }
    .frame(width: size, height: size)
    .shadow(color: .black.opacity(0.18), radius: size * 0.04, y: size * 0.02)
  }
}

@MainActor func placeholderIconImage(_ size: CGFloat) -> NSImage {
  let r = ImageRenderer(content: PlaceholderAppIcon(size: size).padding(4))
  r.scale = 2
  return r.nsImage ?? NSImage()
}

/// Lightweight toast for "this would happen here" messages that are outside the prototype.
@MainActor enum Toast {
  static var panel: GlassPanel?
  static var token = 0

  static func show(_ text: String) {
    Store.shared.note(text)
    panel?.orderOut(nil)
    let p = makePanel(keyable: false)
    let size = host(Text(text).font(.callout).padding(.horizontal, 16).padding(.vertical, 10)
      .glassEffect(in: Capsule()).padding(10), in: p)
    let vf = NSScreen.main!.visibleFrame
    p.setFrame(CGRect(x: vf.midX - size.width / 2, y: vf.minY + 80, width: size.width, height: size.height), display: true)
    p.orderFrontRegardless()
    panel = p
    token += 1
    let t = token
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { if t == token { panel?.orderOut(nil) } }
  }
}
