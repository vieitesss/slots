// PROTOTYPE: throwaway. The keyboard palette from the slot browser ticket, with three ways to comment and edit.
//   A  Inline Comment + Edit button: the Comment under the large view is always a text field; a row holds Copy and Edit.
//   B  Composer + hover toolbar: Tab opens a chat-style composer over the Shot; a toolbar on the Shot holds Edit.
//   C  Focus in place: ↩ focuses the Shot inside the palette (stack and chips go), Comment open, ⌘E opens the editor.
import AppKit
import SwiftUI

@MainActor final class OutsideClick {
  var monitor: Any?
  func start(_ onClick: @escaping () -> Void) {
    stop()
    monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
      MainActor.assumeIsolated { if !Browser.suspended { onClick() } }
    }
  }
  func stop() { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil }
}

@MainActor final class Palette {
  static let shared = Palette()
  var panel: KeyPanel?
  let outside = OutsideClick()
  var scroll: Any?
  var keys: Any?
  var responder: NSKeyValueObservation?
  var scrolled: CGFloat = 0
  /// Top centre the palette grows and shrinks around, so changing size never moves the chips.
  var anchor: CGPoint?

  func toggle() { panel?.isVisible == true ? close() : show() }

  func show() {
    let p = panel ?? {
      let p = makePanel(.zero)
      p.identifier = Browser.id
      p.level = .modalPanel
      let host = NSHostingView(rootView: PaletteView())
      host.sizingOptions = []
      p.contentView = host
      p.setContentSize(host.fittingSize)
      responder = p.observe(\.firstResponder) { p, _ in
        MainActor.assumeIsolated { Store.shared.typing = p.firstResponder is NSTextView && Store.shared.renaming == nil }
      }
      panel = p
      return p
    }()
    let store = Store.shared
    store.composing = false
    store.focusing = false
    store.view(store.current)
    store.hovered = nil
    let vf = NSScreen.main!.visibleFrame
    // The browsing palette (about 560 pt with its shadow room) sits a little above centre; focus grows it downwards.
    anchor = CGPoint(x: vf.midX, y: min(vf.maxY - 10, vf.midY + 340))
    fit(p.frame.size)
    p.makeKeyAndOrderFront(nil)
    // Digits pick Slots, so the Comment must not take focus on open.
    p.makeFirstResponder(nil)
    outside.start { [weak self] in self?.close() }
    startScroll()
  }

  func close() {
    panel?.orderOut(nil); outside.stop()
    if let m = scroll { NSEvent.removeMonitor(m) }; scroll = nil
  }

  /// Sizes the window to the palette, keeping its top centre still.
  func fit(_ size: CGSize) {
    guard let p = panel, let a = anchor, size.width > 0 else { return }
    p.setFrame(CGRect(x: (a.x - size.width / 2).rounded(), y: (a.y - size.height).rounded(), width: size.width, height: size.height), display: true)
  }

  func startScroll() {
    scroll = scroll ?? NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
      MainActor.assumeIsolated {
        guard let self, e.window === self.panel, Store.shared.overCarousel, !Store.shared.focusing else { return e }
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

  // MARK: Comment focus

  /// Puts the cursor at the end of the Comment's text view, once SwiftUI has made it.
  func focusComment() {
    DispatchQueue.main.async {
      guard let p = self.panel, let t = Self.textView(in: p.contentView) else { return }
      p.makeFirstResponder(t)
      t.setSelectedRange(NSRange(location: (t.string as NSString).length, length: 0))
    }
  }

  func leaveComment() { panel?.makeFirstResponder(nil) }

  static func textView(in v: NSView?) -> NSTextView? {
    guard let v else { return nil }
    if let t = v as? NSTextView, t.isEditable { return t }
    for sub in v.subviews { if let t = textView(in: sub) { return t } }
    return nil
  }

  // MARK: Actions the keys and buttons share

  func edit() {
    guard let s = Store.shared.selected, Store.shared.slotIndex(of: s) != nil else { return }
    leaveComment()
    Flow.open(s)
  }

  func openComposer() {
    let store = Store.shared
    guard let s = store.selected else { return }
    store.draft = s.comment
    withAnimation(.snappy(duration: 0.22)) { store.composing = true }
    focusComment()
  }

  func closeComposer(save: Bool) {
    let store = Store.shared
    if save, let s = store.selected { s.comment = store.draft; store.note("Comment saved") } else { store.note("Comment cancelled") }
    leaveComment()
    withAnimation(.snappy(duration: 0.18)) { store.composing = false }
  }

  func enterFocus() {
    let store = Store.shared
    guard store.selected != nil else { return }
    store.overCarousel = false
    store.hovered = nil
    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { store.focusing = true }
    store.note("Focused Shot in place")
    focusComment()
  }

  func exitFocus() {
    leaveComment()
    withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { Store.shared.focusing = false }
    Store.shared.note("Back to the stack")
  }

  // MARK: Keys

  /// A local key monitor rather than onKeyPress: the Comment's text view must keep its own keys, and only a few
  /// (Esc, Tab, and per variant ↩ or ⌘↩) leave it.
  func installKeys() {
    keys = keys ?? NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      MainActor.assumeIsolated { self?.key(e) ?? e }
    }
  }

  func key(_ e: NSEvent) -> NSEvent? {
    let store = Store.shared
    guard let p = panel, p.isVisible, e.window === p, store.renaming == nil else { return e }
    let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
    let cmd = mods.contains(.command), shift = mods.contains(.shift)
    let code = e.keyCode
    let esc = code == 53, ret = code == 36 || code == 76, tab = code == 48 && mods.subtracting(.shift).isEmpty
    let ch = e.charactersIgnoringModifiers?.lowercased() ?? ""

    if p.firstResponder is NSTextView {
      switch store.variant {
      case .A:
        if esc || tab || (ret && cmd) { leaveComment(); store.note("Left the Comment (saved as typed)"); return nil }
      case .B:
        if esc { closeComposer(save: false); return nil }
        if (ret && !shift) || tab { closeComposer(save: true); return nil }
      case .C:
        if esc || (ret && cmd) { exitFocus(); return nil }
        if cmd && ch == "e" { edit(); return nil }
        if tab { leaveComment(); return nil }
      }
      return e
    }

    if store.focusing {
      if esc || (ret && cmd) { exitFocus(); return nil }
      if cmd && ch == "e" { edit(); return nil }
      if tab || ret { focusComment(); return nil }
      if cmd && ch == "c", let s = store.selected { Output.copy(s); return nil }
      return nil
    }

    let shots = store.slots[store.viewing]
    let has = store.selected.map { s in shots.contains { $0 === s } } ?? false
    switch code {
    case 53:
      if store.confirmingClear != nil { store.confirmingClear = nil } else { close() }
      return nil
    case 123, 124, 125, 126:
      let d = code == 126 || code == 123 ? -1 : 1
      store.hovered = nil
      if store.composing { closeComposer(save: false) }
      if cmd, let s = store.selected { store.nudge(s, by: d) } else { store.step(d) }
      return nil
    case 36, 76:
      guard has else { return nil }
      if store.variant == .C { enterFocus() } else { edit() }
      return nil
    case 48:
      guard has, mods.subtracting(.shift).isEmpty else { return e }
      switch store.variant {
      case .A: focusComment()
      case .B: openComposer()
      case .C: enterFocus()
      }
      return nil
    case 51, 117:
      if has, let s = store.selected { store.delete(s) }
      return nil
    default: break
    }
    if cmd && ch == "c" {
      if shift { Output.copySlot(store.viewing) } else if has, let s = store.selected { Output.copy(s) }
      return nil
    }
    if e.characters == "?" { store.showingKeys.toggle(); return nil }
    if cmd && ch == "z" { store.undoDelete(); return nil }
    if cmd && ch == "r" { store.renaming = store.viewing; return nil }
    if mods.isEmpty, let n = Int(ch), (1...5).contains(n) { store.view(n - 1); return nil }
    return e
  }
}

// MARK: - The palette

struct PaletteView: View {
  private var store: Store { .shared }
  static let stage = CGSize(width: 540, height: 330)
  static let focusStage = CGSize(width: 760, height: 470)

  static func hints(_ v: Variant) -> String {
    switch v {
    case .A: "1–5 Slot  ↑↓ Shot  Tab comment  ↩ edit  ⌘C copy  ⌘⇧C copy Slot  ⌫ delete  ⌘R rename  Esc"
    case .B: "1–5 Slot  ↑↓ Shot  Tab comment  ↩ edit  ⌘C copy  ⌘⇧C copy Slot  ⌫ delete  ⌘R rename  Esc"
    case .C: "1–5 Slot  ↑↓ Shot  ↩ open  ⌘C copy  ⌘⇧C copy Slot  ⌫ delete  ⌘R rename  Esc"
    }
  }

  var body: some View {
    let i = store.viewing
    VStack(spacing: 10) {
      if !store.focusing { SlotChips().transition(.opacity) }
      HStack(spacing: 12) {
        if !store.focusing {
          Carousel(shots: store.slots[i]).frame(width: 156, height: Self.stage.height + 44)
            .transition(.move(edge: .leading).combined(with: .opacity))
        }
        stage(i)
      }
      footer
    }
    .padding(14)
    .glassEffect(in: RoundedRectangle(cornerRadius: 26))
    // Room for the glass shadow: a window cut tight to the glass clips the shadow into a hard-cornered rectangle.
    .padding(36)
    .fixedSize()
    .onGeometryChange(for: CGSize.self) { $0.size } action: { Palette.shared.fit($0) }
  }

  @ViewBuilder func stage(_ i: Int) -> some View {
    Group {
      if let shot = store.selected, store.slotIndex(of: shot) == i {
        switch store.variant {
        case .A: InlineStage(shot: shot)
        case .B: ComposerStage(shot: shot)
        case .C: FocusStage(shot: shot)
        }
      } else {
        ContentUnavailableView("Empty Slot", systemImage: "square.dashed",
                               description: Text(store.current == i ? "New captures land here." : "Press 1–5 to look at another Slot."))
          .frame(width: Self.stage.width, height: Self.stage.height + 44)
      }
    }
    .animation(.easeOut(duration: 0.15), value: store.selected?.id)
  }

  @ViewBuilder var footer: some View {
    if store.focusing {
      EmptyView()
    } else {
      HStack(spacing: 8) {
        Group {
          if store.confirmingClear != nil || store.lastDeleted != nil {
            StatusStrip()
          } else if store.showingKeys {
            Text(Self.hints(store.variant)).lineLimit(1).minimumScaleFactor(0.7)
          } else {
            Text("? keys")
          }
        }
        .font(.caption.monospaced()).foregroundStyle(.tertiary)
        if store.variant == .A, store.confirmingClear == nil, store.lastDeleted == nil, let s = store.selected,
           store.slotIndex(of: s) == store.viewing {
          Spacer(minLength: 0)
          KeyButton(title: "Copy", symbol: "doc.on.doc", key: "⌘C") { Output.copy(s) }
          KeyButton(title: "Edit", symbol: "pencil", key: "↩") { Palette.shared.edit() }
        }
      }
      .frame(height: 28)
    }
  }
}

/// A small glass button that names its key, so the button teaches the shortcut.
struct KeyButton: View {
  let title: String
  let symbol: String
  let key: String
  var prominent = false
  let action: () -> Void

  var body: some View {
    let b = Button(action: action) {
      HStack(spacing: 5) {
        Image(systemName: symbol)
        Text(title)
        Text(key).font(.caption.monospaced()).foregroundStyle(.secondary)
      }
    }
    .controlSize(.small)
    if prominent { b.buttonStyle(.glassProminent) } else { b.buttonStyle(.glass) }
  }
}

/// The large view of the selected Shot, fitted into `box`. A click only selects; it never opens the editor.
struct BigShot: View {
  let shot: Shot
  var box = PaletteView.stage

  var body: some View {
    let fit = fitted(shot.pointSize, in: box)
    Image(nsImage: shot.nsImage).resizable().frame(width: fit.width, height: fit.height)
      .clipShape(RoundedRectangle(cornerRadius: 10))
      .onDrag { Output.dragShot(shot) }
      .contextMenu { ShotMenu(shot: shot) }
  }
}

/// Read-only Comment under the large view.
struct CommentLine: View {
  let shot: Shot
  var empty = "No Comment"

  var body: some View {
    Text(shot.comment.isEmpty ? empty : shot.comment)
      .font(.callout).lineLimit(2).multilineTextAlignment(.center)
      .foregroundStyle(shot.comment.isEmpty ? .tertiary : .secondary)
      .frame(width: PaletteView.stage.width, height: 38, alignment: .top)
  }
}

/// An editable Comment: a text view whose height follows its text between `lines`, like the editor's Comment.
struct CommentEditor: View {
  @Binding var text: String
  let width: CGFloat
  var lines: ClosedRange<Int> = 2...4
  var placeholder = "Add a comment"
  static let size: CGFloat = 13
  static let line = NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: size))

  var body: some View {
    TextEditor(text: $text)
      .font(.system(size: Self.size))
      .scrollContentBackground(.hidden)
      .frame(width: width, height: height)
      .overlay(alignment: .topLeading) {
        if text.isEmpty {
          Text(placeholder).font(.system(size: Self.size)).foregroundStyle(.tertiary).padding(.leading, 5).allowsHitTesting(false)
        }
      }
  }

  var height: CGFloat {
    let t = text.isEmpty || text.hasSuffix("\n") ? text + " " : text
    let r = (t as NSString).boundingRect(with: CGSize(width: width - 14, height: .greatestFiniteMagnitude),
                                         options: [.usesLineFragmentOrigin, .usesFontLeading],
                                         attributes: [.font: NSFont.systemFont(ofSize: Self.size)])
    return min(max(ceil(r.height), Self.line * CGFloat(lines.lowerBound)), Self.line * CGFloat(lines.upperBound)) + 4
  }
}

// MARK: - A: inline Comment + Edit button

struct InlineStage: View {
  @Bindable var shot: Shot
  private var store: Store { .shared }

  var body: some View {
    VStack(spacing: 8) {
      BigShot(shot: shot).frame(width: PaletteView.stage.width, height: PaletteView.stage.height)
      CommentEditor(text: $shot.comment, width: PaletteView.stage.width - 16)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(store.typing ? 0.9 : 0)))
        .overlay(alignment: .topTrailing) {
          Text(store.typing ? "⌘↩" : "Tab").font(.caption2.monospaced()).foregroundStyle(.tertiary).padding(6).allowsHitTesting(false)
        }
        .animation(.easeOut(duration: 0.12), value: store.typing)
    }
    .id(shot.id)
    .transition(.opacity)
  }
}

// MARK: - B: composer + hover toolbar

struct ComposerStage: View {
  let shot: Shot
  private var store: Store { .shared }

  var body: some View {
    VStack(spacing: 6) {
      BigShot(shot: shot)
        .overlay(alignment: .topTrailing) {
          if store.overStage && !store.composing {
            toolbar.padding(8).transition(.opacity)
          }
        }
        .overlay(alignment: .bottom) {
          if store.composing {
            composer(width: fitted(shot.pointSize, in: PaletteView.stage).width)
              .transition(.move(edge: .bottom).combined(with: .opacity))
          }
        }
        .frame(width: PaletteView.stage.width, height: PaletteView.stage.height)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { store.overStage = h } }
      CommentLine(shot: shot, empty: "No Comment · Tab to add one")
        .contentShape(Rectangle())
        .onTapGesture { Palette.shared.openComposer() }
    }
    .id(shot.id)
    .transition(.opacity)
  }

  var toolbar: some View {
    HStack(spacing: 2) {
      tool("text.bubble", "Comment  Tab") { Palette.shared.openComposer() }
      tool("pencil", "Edit  ↩") { Palette.shared.edit() }
      tool("doc.on.doc", "Copy  ⌘C") { Output.copy(shot) }
    }
    .padding(3)
    .glassEffect(in: Capsule())
  }

  func tool(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) { Image(systemName: symbol).frame(width: 26, height: 22) }
      .buttonStyle(.borderless).help(help)
  }

  func composer(width: CGFloat) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      CommentEditor(text: Bindable(store).draft, width: max(width - 40, 300), lines: 1...5)
      Text("↩ save   ⇧↩ new line   Esc cancel").font(.caption2.monospaced()).foregroundStyle(.tertiary).padding(.leading, 5)
    }
    .padding(10)
    .glassEffect(in: RoundedRectangle(cornerRadius: 16))
    .padding(10)
  }
}

// MARK: - C: focus in place

struct FocusStage: View {
  @Bindable var shot: Shot
  private var store: Store { .shared }

  var body: some View {
    if store.focusing {
      let box = PaletteView.focusStage
      let width = max(fitted(shot.pointSize, in: box).width, 460)
      VStack(spacing: 10) {
        BigShot(shot: shot, box: box)
        CommentEditor(text: $shot.comment, width: width, lines: 2...6)
        HStack(spacing: 8) {
          if let s = store.slotIndex(of: shot) {
            Text("\(s + 1)  \(store.names[s])").font(.callout).foregroundStyle(.secondary)
          }
          Spacer(minLength: 12)
          KeyButton(title: "Copy", symbol: "doc.on.doc", key: "⌘C") { Output.copy(shot) }
          KeyButton(title: "Edit", symbol: "pencil", key: "⌘E") { Palette.shared.edit() }
          KeyButton(title: "Done", symbol: "checkmark", key: "⌘↩", prominent: true) { Palette.shared.exitFocus() }
        }
        .frame(width: width)
      }
      .transition(.scale(scale: 0.9).combined(with: .opacity))
    } else {
      VStack(spacing: 6) {
        BigShot(shot: shot)
          .overlay(alignment: .bottomTrailing) {
            Text("↩").font(.caption.monospaced()).padding(.horizontal, 8).padding(.vertical, 3)
              .glassEffect(in: Capsule()).padding(8).allowsHitTesting(false)
          }
          .onTapGesture { Palette.shared.enterFocus() }
          .frame(width: PaletteView.stage.width, height: PaletteView.stage.height)
        CommentLine(shot: shot)
      }
      .id(shot.id)
      .transition(.opacity)
    }
  }
}

// MARK: - Chips and stack, unchanged from the slot browser prototype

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
/// its outer half past the one in front. Hover brings a Shot forward without selecting it.
struct Carousel: View {
  let shots: [Shot]
  private var store: Store { .shared }
  static let thumb = CGSize(width: 128, height: 80)
  static let shrink: CGFloat = 0.14
  static let visible = 3

  static func scale(_ n: Int) -> CGFloat { 1 - shrink * CGFloat(n) }

  static func offset(_ n: Int) -> CGFloat {
    (thumb.height / 2) * (n == 0 ? 0 : (1 + (1..<max(n, 1)).reduce(0) { $0 + scale($1) }))
  }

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
          ShotThumb(shot: shot, size: Self.thumb, selected: d == 0, onTap: {
            store.hovered = nil
            if store.composing { Palette.shared.closeComposer(save: false) }
            store.selected = shot
          })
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
