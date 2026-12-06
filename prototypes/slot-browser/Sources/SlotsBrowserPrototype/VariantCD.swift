// PROTOTYPE: throwaway. Variant C (native menu + window) and variant D (keyboard palette).
import AppKit
import SwiftUI

// MARK: - C: native NSMenu from the icon

final class ClosureItem: NSMenuItem {
  var run: () -> Void = {}
  convenience init(_ title: String, key: String = "", mods: NSEvent.ModifierFlags = [], _ run: @escaping () -> Void) {
    self.init(title: title, action: #selector(fire), keyEquivalent: key)
    keyEquivalentModifierMask = mods
    target = self
    self.run = run
  }
  @objc func fire() { run() }
}

@MainActor final class NativeMenu {
  static let shared = NativeMenu()

  func show() {
    let store = Store.shared
    let menu = NSMenu()
    menu.addItem(ClosureItem("Capture", key: "2", mods: [.command, .shift]) { Flow.capture() })
    menu.addItem(.separator())
    menu.addItem(NSMenuItem.sectionHeader(title: "Slots"))
    for i in 0..<5 {
      let shots = store.slots[i]
      let item = NSMenuItem(title: "\(i + 1)  \(store.names[i])", action: nil, keyEquivalent: "")
      item.state = store.current == i ? .on : .off
      item.badge = shots.isEmpty ? nil : NSMenuItemBadge(count: shots.count)
      let sub = NSMenu()
      for (k, shot) in shots.enumerated() {
        let title = shot.comment.isEmpty ? "Shot \(k + 1)" : String(shot.comment.split(separator: "\n").first ?? "")
        let s = ClosureItem(title) { Flow.open(shot) }
        s.image = thumbnail(shot, height: 34)
        s.toolTip = shot.comment
        let actions = NSMenu()
        actions.addItem(ClosureItem("Open in Editor") { Flow.open(shot) })
        actions.addItem(ClosureItem("Copy") { Output.copy(shot) })
        actions.addItem(ClosureItem("Copy Image") { Output.copyImage(shot) })
        let cc = ClosureItem("Copy Comment") { Output.copyComment(shot) }
        cc.isEnabled = !shot.comment.isEmpty
        actions.addItem(cc)
        actions.addItem(.separator())
        actions.addItem(ClosureItem("Delete") { store.delete(shot) })
        s.submenu = actions
        sub.addItem(s)
      }
      if shots.isEmpty { sub.addItem(withTitle: "Empty", action: nil, keyEquivalent: "").isEnabled = false }
      sub.addItem(.separator())
      let mc = ClosureItem("Make Current Slot") { store.makeCurrent(i) }
      mc.isEnabled = store.current != i
      sub.addItem(mc)
      let cs = ClosureItem("Copy Slot") { Output.copySlot(i) }
      cs.isEnabled = !shots.isEmpty
      sub.addItem(cs)
      let cc = ClosureItem("Copy Slot Comments") { Output.copySlotComments(i) }
      cc.isEnabled = shots.contains { !$0.comment.isEmpty }
      sub.addItem(cc)
      sub.addItem(ClosureItem("Show in Window…") { store.view(i); SlotsWindow.shared.show() })
      sub.addItem(.separator())
      let clear = ClosureItem("Clear Slot…") { self.confirmClear(i) }
      clear.isEnabled = !shots.isEmpty
      sub.addItem(clear)
      item.submenu = sub
      menu.addItem(item)
    }
    menu.addItem(.separator())
    let copyCurrent = ClosureItem("Copy Current Slot", key: "c", mods: [.command, .shift]) { Output.copySlot(store.current) }
    copyCurrent.isEnabled = !store.slots[store.current].isEmpty
    menu.addItem(copyCurrent)
    menu.addItem(ClosureItem("Open Slots…", key: "1", mods: [.command, .shift]) { SlotsWindow.shared.show() })
    menu.addItem(.separator())
    menu.addItem(ClosureItem("Quit Prototype", key: "q") { NSApp.terminate(nil) })
    let b = AppDelegate.shared.iconButton
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: b.bounds.height + 6), in: b)
  }

  func thumbnail(_ shot: Shot, height: CGFloat) -> NSImage {
    let size = CGSize(width: min(height * shot.aspect, height * 2.2), height: height)
    return NSImage(size: size, flipped: false) { r in
      NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).addClip()
      shot.nsImage.draw(in: r)
      return true
    }
  }

  func confirmClear(_ i: Int) {
    let a = NSAlert()
    a.messageText = "Clear “\(Store.shared.names[i])”?"
    a.informativeText = "\(Store.shared.slots[i].count) Shots will be deleted."
    a.addButton(withTitle: "Clear").hasDestructiveAction = true
    a.addButton(withTitle: "Cancel")
    NSApp.activate()
    if a.runModal() == .alertFirstButtonReturn { Store.shared.clear(i) }
  }
}

// MARK: - C: the Slots window

@MainActor final class SlotsWindow {
  static let shared = SlotsWindow()
  var window: NSWindow?

  func show() {
    let w = window ?? {
      let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                       backing: .buffered, defer: false)
      w.identifier = Browser.id
      w.isReleasedWhenClosed = false
      window = w  // before the content, so the view can set the title on first render
      let hc = NSHostingController(rootView: SlotsWindowView())
      hc.sceneBridgingOptions = [.toolbars]
      w.contentViewController = hc
      w.setContentSize(CGSize(width: 900, height: 620))
      w.center()
      return w
    }()
    NSApp.activate()
    w.makeKeyAndOrderFront(nil)
  }

  func close() { window?.orderOut(nil) }
}

struct SlotsWindowView: View {
  private var store: Store { .shared }

  func titles(_ i: Int) -> [String] {
    [store.names[i], (store.current == i ? "Current Slot · " : "") + "\(store.slots[i].count) Shots"]
  }

  var body: some View {
    let i = store.viewing
    NavigationSplitView {
      List(selection: Binding(get: { store.viewing }, set: { if let v = $0 { store.view(v) } })) {
        ForEach(0..<5, id: \.self) { k in SidebarRow(index: k).tag(k) }
      }
      .navigationSplitViewColumnWidth(min: 200, ideal: 220)
    } detail: {
      ScrollView {
        if store.slots[i].isEmpty {
          ContentUnavailableView("Empty Slot", systemImage: "square.dashed",
                                 description: Text("Drag Shots onto it in the sidebar, or make it Current and capture."))
            .padding(.top, 120)
        } else {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 18)], spacing: 22) {
            ForEach(Array(store.slots[i].enumerated()), id: \.element.id) { k, shot in
              VStack(alignment: .leading, spacing: 6) {
                ShotThumb(shot: shot, size: CGSize(width: 240, height: 150), fill: false, selected: store.selected === shot,
                          onTap: { store.selected = shot })
                HStack(alignment: .firstTextBaseline) {
                  Text("\(k + 1)").font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                  Text(shot.comment.isEmpty ? "No Comment" : shot.comment).font(.callout).lineLimit(3)
                    .foregroundStyle(shot.comment.isEmpty ? .tertiary : .primary)
                }
              }
              .frame(width: 240)
            }
          }
          .padding(24)
        }
      }
      .safeAreaInset(edge: .bottom) { StatusStrip().padding(12) }
      // The title bridge shows "Untitled" here, so the window title is set directly.
      .onChange(of: titles(i), initial: true) {
        SlotsWindow.shared.window?.title = titles(i)[0]
        SlotsWindow.shared.window?.subtitle = titles(i)[1]
      }
      .toolbar {
        ToolbarItem {
          Button("Capture", systemImage: "camera.viewfinder") { Flow.capture() }
        }
        ToolbarItem {
          Button("Make Current", systemImage: "smallcircle.filled.circle") { store.makeCurrent(i) }.disabled(store.current == i)
        }
        ToolbarItemGroup {
          Button("Copy Comments", systemImage: "text.quote") { Output.copySlotComments(i) }
            .disabled(!store.slots[i].contains { !$0.comment.isEmpty })
          Button("Copy Slot", systemImage: "doc.on.doc") { Output.copySlot(i) }.disabled(store.slots[i].isEmpty)
        }
        ToolbarItem {
          Menu("More", systemImage: "ellipsis") { SlotMenu(index: i) }
        }
      }
    }
    .frame(minWidth: 700, minHeight: 460)
    .onDeleteCommand { if let s = store.selected { store.delete(s) } }
    .onCopyCommand {
      guard let s = store.selected else { return [] }
      Output.copy(s)
      return []
    }
  }
}

struct SidebarRow: View {
  let index: Int
  private var targeted: Bool { Store.shared.dropTarget == "slot-\(index)" }
  private var store: Store { .shared }

  var body: some View {
    HStack {
      Text("\(index + 1)").font(.body.monospacedDigit()).foregroundStyle(.secondary).frame(width: 16)
      SlotName(index: index, font: .body)
      Spacer()
      if store.current == index { CurrentBadge(compact: true) }
      Text(store.slots[index].isEmpty ? "" : "\(store.slots[index].count)").font(.caption).foregroundStyle(.secondary)
    }
    .padding(.vertical, 3)
    .background(targeted ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
    .onDrop(of: [.fileURL], isTargeted: Store.shared.target("slot-\(index)")) { _ in Drop.onSlot(index) }
    .onDrag { Output.dragSlot(index) }
    .contextMenu { SlotMenu(index: index) }
  }
}

// MARK: - D: keyboard palette

@MainActor final class Palette {
  static let shared = Palette()
  var panel: KeyPanel?
  let outside = OutsideClick()
  var scroll: Any?
  var scrolled: CGFloat = 0

  func toggle() { panel?.isVisible == true ? close() : show() }

  /// Scrolling over the carousel moves the selection: one Shot per wheel notch, or per 24 pt of trackpad travel.
  func startScroll() {
    scroll = scroll ?? NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
      MainActor.assumeIsolated {
        guard let self, e.window === self.panel, Store.shared.overCarousel else { return e }
        let dy = e.scrollingDeltaY
        Store.shared.hovered = nil
        if !e.hasPreciseScrollingDeltas { if dy != 0 { Store.shared.step(dy > 0 ? -1 : 1) }; return nil }
        if e.phase == .began { self.scrolled = 0 }
        self.scrolled += dy
        while abs(self.scrolled) >= 24 {
          Store.shared.step(self.scrolled > 0 ? -1 : 1)
          self.scrolled -= self.scrolled > 0 ? 24 : -24
        }
        return nil
      }
    }
  }

  func show() {
    let p = panel ?? {
      let p = makePanel(.zero)
      p.identifier = Browser.id
      p.level = .modalPanel
      let host = NSHostingView(rootView: PaletteView())
      p.contentView = host
      p.setContentSize(host.fittingSize)
      panel = p
      return p
    }()
    let vf = NSScreen.main!.visibleFrame
    let size = p.frame.size
    p.setFrameOrigin(CGPoint(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2 + 60))
    Store.shared.view(Store.shared.current)
    Store.shared.hovered = nil
    p.makeKeyAndOrderFront(nil)
    outside.start { [weak self] in self?.close() }
    startScroll()
  }

  func close() {
    panel?.orderOut(nil); outside.stop()
    if let m = scroll { NSEvent.removeMonitor(m) }; scroll = nil
  }
}

struct PaletteView: View {
  private var store: Store { .shared }
  @FocusState private var focused: Bool
  static let stage = CGSize(width: 540, height: 330)
  static let hints = "1–5 Slot  ↑↓ Shot  ⌘↑↓ reorder  ↩ edit  ⌘C copy  ⌘⇧C copy Slot  ⌫ delete  ⌘Z undo  ⌘R rename  Esc"

  var body: some View {
    let i = store.viewing
    VStack(spacing: 10) {
      SlotChips()
      HStack(spacing: 12) {
        Carousel(shots: store.slots[i]).frame(width: 156, height: Self.stage.height + 44)
        stage(i)
      }
      footer
    }
    .padding(14)
    .glassEffect(in: RoundedRectangle(cornerRadius: 26))
    // Room for the glass shadow: a window cut tight to the glass clips the shadow into a hard-cornered rectangle.
    .padding(36)
    .fixedSize()
    .focusable()
    .focusEffectDisabled()
    .focused($focused)
    .onAppear { focused = true }
    .onChange(of: store.renaming) { _, new in if new == nil { focused = true } }
    .onChange(of: store.selected?.id) { focused = true }
    .onKeyPress(phases: .down) { handle($0) }
  }

  func stage(_ i: Int) -> some View {
    Group {
      if let shot = store.selected, store.slotIndex(of: shot) == i {
        let fit = fitted(shot.pointSize, in: Self.stage)
        VStack(spacing: 6) {
          Image(nsImage: shot.nsImage).resizable().frame(width: fit.width, height: fit.height)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .onDrag { Output.dragShot(shot) }
            .onTapGesture(count: 2) { Flow.open(shot) }
            .contextMenu { ShotMenu(shot: shot) }
            .frame(width: Self.stage.width, height: Self.stage.height)
          Text(shot.comment.isEmpty ? "No Comment" : shot.comment)
            .font(.callout).lineLimit(2).multilineTextAlignment(.center)
            .foregroundStyle(shot.comment.isEmpty ? .tertiary : .secondary)
            .frame(width: Self.stage.width, height: 38, alignment: .top)
        }
        .id(shot.id)
        .transition(.opacity)
      } else {
        ContentUnavailableView("Empty Slot", systemImage: "square.dashed",
                               description: Text(store.current == i ? "New captures land here." : "Press 1–5 to look at another Slot."))
          .frame(width: Self.stage.width, height: Self.stage.height + 44)
      }
    }
    .animation(.easeOut(duration: 0.15), value: store.selected?.id)
  }

  var footer: some View {
    Group {
      if store.confirmingClear != nil || store.lastDeleted != nil {
        StatusStrip()
      } else if store.showingKeys {
        Text(Self.hints).lineLimit(1).minimumScaleFactor(0.7)
      } else {
        Text("? keys")
      }
    }
    .font(.caption.monospaced()).foregroundStyle(.tertiary)
    .frame(height: 26)
  }

  func handle(_ press: KeyPress) -> KeyPress.Result {
    if store.renaming != nil { return .ignored }
    let cmd = press.modifiers.contains(.command), shift = press.modifiers.contains(.shift)
    let shots = store.slots[store.viewing]
    let idx = store.selected.flatMap { s in shots.firstIndex { $0 === s } }
    switch press.key {
    case .escape:
      if store.confirmingClear != nil { store.confirmingClear = nil } else { Palette.shared.close() }
      return .handled
    case .upArrow, .downArrow, .leftArrow, .rightArrow:
      let d = press.key == .upArrow || press.key == .leftArrow ? -1 : 1
      store.hovered = nil
      if cmd, let s = store.selected { store.nudge(s, by: d) }
      else { store.step(d) }
      return .handled
    case .return:
      if let s = store.selected, idx != nil { Flow.open(s) }
      return .handled
    case .delete, .deleteForward:
      if let s = store.selected, idx != nil { store.delete(s) }
      return .handled
    default: break
    }
    let ch = press.characters.lowercased()
    if cmd && ch == "c" {
      if shift { Output.copySlot(store.viewing) } else if let s = store.selected, idx != nil { Output.copy(s) }
      return .handled
    }
    if press.characters == "?" { store.showingKeys.toggle(); return .handled }
    if cmd && ch == "z" { store.undoDelete(); return .handled }
    if cmd && ch == "r" { store.renaming = store.viewing; return .handled }
    if !cmd, let n = Int(ch), (1...5).contains(n) { store.view(n - 1); return .handled }
    return .ignored
  }
}

/// The five Slots as quiet text chips; only the one being viewed gets a background.
struct SlotChips: View {
  private var store: Store { .shared }

  var body: some View {
    HStack(spacing: 2) {
      ForEach(0..<5, id: \.self) { k in
        let on = store.viewing == k
        HStack(spacing: 5) {
          Text("\(k + 1)").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(.tertiary)
          SlotName(index: k, font: .callout.weight(on ? .semibold : .regular))
          if store.current == k { Circle().fill(.tint).frame(width: 5, height: 5).help("Current Slot") }
        }
        .foregroundStyle(on ? .primary : .secondary)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background { if on || store.dropTarget == "slot-\(k)" { Capsule().fill(.quaternary) } }
        .contentShape(Capsule())
        .onTapGesture { store.view(k) }
        .onDrop(of: [.fileURL], isTargeted: store.target("slot-\(k)")) { _ in Drop.onSlot(k) }
        .contextMenu { SlotMenu(index: k) }
      }
      Spacer(minLength: 0)
    }
    .animation(.snappy, value: store.viewing)
  }
}

/// Narrowing stack: the selected Shot is centred at full size; each step away is 14% smaller and shows only
/// its outer half past the one in front. Flat: no tilt or perspective.
/// Hover keeps every Shot where it is: the hovered one grows to full size on top, and the rest re-layer behind it
/// by distance from it, so the Shots between it and the selected one stay in view.
/// Hover is worked out against the resting stack, not the drawn one. The hovered Shot grows over its neighbours,
/// so testing the drawn thumbs would change the answer under a still pointer and make hover flicker.
struct Carousel: View {
  let shots: [Shot]
  private var store: Store { .shared }
  static let thumb = CGSize(width: 128, height: 80)
  static let shrink: CGFloat = 0.14
  static let visible = 3

  static func scale(_ n: Int) -> CGFloat { 1 - shrink * CGFloat(n) }

  /// Centre of the thumb `n` steps away: the selected half, then the visible half of every level in between.
  static func offset(_ n: Int) -> CGFloat {
    (thumb.height / 2) * (n == 0 ? 0 : (1 + (1..<max(n, 1)).reduce(0) { $0 + scale($1) }))
  }

  /// The Shot whose visible part of the resting stack contains `p`: of the thumbs under it, the one nearest the centre.
  static func hit(_ p: CGPoint, in size: CGSize, count: Int, center: Int) -> Int? {
    (0..<count).filter { k in
      let n = abs(k - center)
      guard n <= visible else { return false }
      let s = scale(n), y = size.height / 2 + (k < center ? -1 : 1) * offset(n)
      return abs(p.y - y) <= thumb.height * s / 2 && abs(p.x - size.width / 2) <= thumb.width * s / 2
    }.min { abs($0 - center) < abs($1 - center) }
  }

  var body: some View {
    let center = shots.firstIndex { $0 === store.selected } ?? 0
    let hovered = shots.firstIndex { $0 === store.hovered }
    let focus = hovered ?? center
    GeometryReader { geo in
      ZStack {
        ForEach(Array(shots.enumerated()), id: \.element.id) { k, shot in
          let d = k - center
          let n = abs(d)
          let shown = min(n, Self.visible + 1)
          let front = k == focus
          ShotThumb(shot: shot, size: Self.thumb, selected: d == 0, onTap: { store.hovered = nil; store.selected = shot })
            .shadow(color: .black.opacity(front ? 0.28 : 0.14), radius: front ? 7 : 3, y: 2)
            .scaleEffect(front ? 1 : Self.scale(shown) * (hovered == nil ? 1 : 0.94))
            .offset(y: (d < 0 ? -1 : 1) * Self.offset(shown))
            .opacity(n > Self.visible ? 0 : 1)
            .zIndex(Double(-abs(k - focus)))
            .allowsHitTesting(n <= Self.visible)
        }
      }
      .frame(width: geo.size.width, height: geo.size.height)
      .contentShape(Rectangle())
      .onContinuousHover { phase in
        switch phase {
        case .active(let p):
          store.overCarousel = true
          let k = Self.hit(p, in: geo.size, count: shots.count, center: center)
          store.hovered = k == center ? nil : k.map { shots[$0] }
        case .ended:
          store.overCarousel = false
          store.hovered = nil
        }
      }
    }
    .animation(.spring(response: 0.32, dampingFraction: 0.86), value: [center, hovered ?? -1])
  }
}
