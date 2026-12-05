// PROTOTYPE: throwaway. The corner Preview in three variants.
import AppKit
import SwiftUI

@MainActor @Observable final class PreviewModel {
  let shot: Shot
  let variant: Variant
  var remaining = PreviewController.timeout
  var hovering = false
  init(shot: Shot, variant: Variant) { self.shot = shot; self.variant = variant }
  var fraction: Double { max(0, remaining / PreviewController.timeout) }
}

@MainActor final class PreviewController {
  static let shared = PreviewController()
  static let timeout = 5.0

  var model: PreviewModel?
  var panel: KeyPanel?
  var timer: Timer?
  var monitor: Any?
  /// Kept alive, invisible, while a drag-out is still in flight.
  var draggedPanel: KeyPanel?

  func show(_ shot: Shot) {
    if let m = model { file(m.shot, nil, how: "Filed by next capture") }
    draggedPanel?.close(); draggedPanel = nil
    let m = PreviewModel(shot: shot, variant: Store.shared.variant(.preview))
    model = m
    let size: CGSize = switch m.variant {
    case .A: CGSize(width: 260, height: 230)
    case .B: CGSize(width: 470, height: 110)
    case .C: CGSize(width: 250, height: 330)
    }
    let screen = NSScreen.screens.first { Grab.displayID($0) == shot.screenID } ?? NSScreen.main!
    let vf = screen.visibleFrame
    let p = makePanel(CGRect(x: vf.maxX - size.width - 12, y: vf.minY + 12, width: size.width, height: size.height))
    p.level = .statusBar
    // C only reacts over the bubble until it has expanded.
    let hot: CGRect? = m.variant == .C ? CGRect(x: size.width - 180, y: 0, width: 180, height: 130) : nil
    p.contentView = HoverHost(model: m, hot: hot, root: PreviewRoot(model: m, actions: self))
    p.alphaValue = 0
    p.orderFrontRegardless()
    NSAnimationContext.runAnimationGroup { $0.duration = 0.18; p.animator().alphaValue = 1 }
    panel = p
    timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      MainActor.assumeIsolated { self?.handle(e) ?? e }
    }
  }

  private func tick() {
    guard let m = model, !m.hovering else { return }
    m.remaining -= 1.0 / 30
    if m.remaining <= 0 { file(m.shot, nil, how: "Auto-filed after \(Int(Self.timeout)) s") }
  }

  private func handle(_ e: NSEvent) -> NSEvent? {
    guard let m = model, m.hovering else { return e }
    let cmd = e.modifierFlags.contains(.command)
    let ch = e.charactersIgnoringModifiers?.lowercased() ?? ""
    if cmd && ch == "s" { file(m.shot, nil, how: "⌘S"); return nil }
    if cmd && ch == "c" { copy(); return nil }
    if !cmd, let n = Int(ch), (1...5).contains(n) { file(m.shot, n - 1, how: "Key \(n)"); return nil }
    if e.keyCode == 36 { openEditor(); return nil }
    return e
  }

  func file(_ shot: Shot, _ slot: Int?, how: String) {
    Store.shared.file(shot, into: slot, how: how)
    close()
  }

  func copy() {
    guard let m = model else { return }
    let shot = m.shot
    Task { await Render.copy(shot) }
    file(shot, nil, how: "Copied + filed")
  }

  func discard() {
    Store.shared.note("Discarded from Preview")
    close()
  }

  func openEditor() {
    guard let m = model else { return }
    close()
    EditorController.shared.open(m.shot, saved: false)
  }

  func dragStarted() -> NSItemProvider {
    guard let m = model, let p = panel else { return NSItemProvider() }
    let url = Render.tempPNG(m.shot)
    Store.shared.file(m.shot, how: "Dragged out + filed")
    stop()
    p.alphaValue = 0
    p.ignoresMouseEvents = true
    draggedPanel = p
    panel = nil
    model = nil
    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self, weak p] in
      if let p, self?.draggedPanel === p { p.close(); self?.draggedPanel = nil }
    }
    return NSItemProvider(contentsOf: url) ?? NSItemProvider()
  }

  private func stop() {
    timer?.invalidate(); timer = nil
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
  }

  func close() {
    stop()
    if let p = panel {
      NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; p.animator().alphaValue = 0 }, completionHandler: { p.close() })
    }
    panel = nil
    model = nil
  }
}

/// Tracks hover with an AppKit tracking area so it works while another app is active,
/// and makes the panel key on hover so ⌘S, ⌘C and 1–5 reach us.
final class HoverHost<Root: View>: NSView {
  let model: PreviewModel
  let hot: CGRect?
  private var area: NSTrackingArea?

  init(model: PreviewModel, hot: CGRect?, root: Root) {
    self.model = model
    self.hot = hot
    super.init(frame: .zero)
    let host = NSHostingView(rootView: root)
    host.autoresizingMask = [.width, .height]
    addSubview(host)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layout() {
    super.layout()
    subviews.first?.frame = bounds
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let area { removeTrackingArea(area) }
    let r = model.hovering ? bounds : (hot ?? bounds)
    let a = NSTrackingArea(rect: r, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
    addTrackingArea(a)
    area = a
  }

  override func mouseEntered(with event: NSEvent) {
    model.hovering = true
    window?.makeKey()
    updateTrackingAreas()
  }

  override func mouseExited(with event: NSEvent) {
    model.hovering = false
    updateTrackingAreas()
  }
}

struct PreviewRoot: View {
  let model: PreviewModel
  let actions: PreviewController

  var body: some View {
    Group {
      switch model.variant {
      case .A: CornerCard(model: model, actions: actions)
      case .B: SlotRailCapsule(model: model, actions: actions)
      case .C: MorphBubble(model: model, actions: actions)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    .padding(8)
  }
}

struct Thumb: View {
  let model: PreviewModel
  let actions: PreviewController
  let size: CGSize
  var radius: CGFloat = 10

  var body: some View {
    Image(nsImage: model.shot.thumbnail)
      .resizable()
      .aspectRatio(contentMode: .fit)
      .frame(maxWidth: size.width, maxHeight: size.height)
      .clipShape(RoundedRectangle(cornerRadius: radius))
      .contentShape(Rectangle())
      .onTapGesture { actions.openEditor() }
      .onDrag { actions.dragStarted() }
      .help("Click to edit · drag out to drop into a chat")
  }
}

struct SlotButton: View {
  let index: Int
  let actions: PreviewController
  var ring: Double? = nil
  private var store: Store { .shared }

  var body: some View {
    Button { if let m = actions.model { actions.file(m.shot, index, how: "Slot strip \(index + 1)") } } label: {
      Text("\(index + 1)").font(.system(size: 13, weight: .semibold)).monospacedDigit().frame(width: 18, height: 18)
    }
    .buttonStyle(index == store.current ? AnyPrimitiveButtonStyle(.glassProminent) : AnyPrimitiveButtonStyle(.glass))
    .buttonBorderShape(.circle)
    .overlay {
      if let ring {
        Circle().trim(from: 0, to: ring).stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
          .rotationEffect(.degrees(-90)).padding(-3).allowsHitTesting(false)
      }
    }
    .help("\(store.names[index]) · \(store.slots[index].count) Shots")
  }
}

struct IconButton: View {
  let symbol: String
  let help: String
  let action: () -> Void
  var body: some View {
    Button(action: action) { Image(systemName: symbol).frame(width: 18, height: 18) }
      .buttonStyle(.glass).buttonBorderShape(.circle).help(help)
  }
}

struct KeyHints: View {
  var body: some View {
    Text("⌘S file · 1–5 Slot · ⌘C copy · ↩ edit")
      .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
      .padding(.horizontal, 8).padding(.vertical, 3)
      .glassEffect(in: Capsule())
  }
}

/// A: thumbnail card with a thin countdown bar; actions and Slot strip appear on hover.
struct CornerCard: View {
  let model: PreviewModel
  let actions: PreviewController

  var body: some View {
    VStack(alignment: .trailing, spacing: 8) {
      ZStack(alignment: .top) {
        Thumb(model: model, actions: actions, size: CGSize(width: 220, height: 130))
          .overlay(alignment: .bottom) {
            GeometryReader { g in
              Capsule().fill(.white.opacity(0.9)).frame(width: g.size.width * model.fraction, height: 3)
            }
            .frame(height: 3).padding(.horizontal, 8).padding(.bottom, 6)
            .opacity(model.hovering ? 0 : 1)
          }
        HStack {
          IconButton(symbol: "xmark", help: "Discard") { actions.discard() }
          Spacer()
          IconButton(symbol: "doc.on.doc", help: "Copy (⌘C)") { actions.copy() }
        }
        .padding(6)
        .opacity(model.hovering ? 1 : 0)
      }
      .padding(5)
      .glassEffect(in: RoundedRectangle(cornerRadius: 15))
      HStack(spacing: 6) {
        ForEach(0..<5, id: \.self) { SlotButton(index: $0, actions: actions) }
      }
      .opacity(model.hovering ? 1 : 0)
      .offset(y: model.hovering ? 0 : -6)
    }
    .animation(.snappy(duration: 0.2), value: model.hovering)
    .fixedSize()
  }
}

/// B: wide capsule, Slot rail always visible, countdown ring on the Current Slot.
struct SlotRailCapsule: View {
  let model: PreviewModel
  let actions: PreviewController
  private var store: Store { .shared }

  var body: some View {
    VStack(alignment: .trailing, spacing: 6) {
      KeyHints().opacity(model.hovering ? 1 : 0)
      HStack(spacing: 10) {
        Thumb(model: model, actions: actions, size: CGSize(width: 100, height: 60), radius: 12)
        HStack(spacing: 6) {
          ForEach(0..<5, id: \.self) { i in
            SlotButton(index: i, actions: actions, ring: i == store.current && !model.hovering ? model.fraction : nil)
          }
        }
        IconButton(symbol: "doc.on.doc", help: "Copy (⌘C)") { actions.copy() }
        IconButton(symbol: "xmark", help: "Discard") { actions.discard() }
      }
      .padding(8)
      .padding(.trailing, 4)
      .glassEffect(in: Capsule())
    }
    .animation(.snappy(duration: 0.2), value: model.hovering)
    .fixedSize()
  }
}

/// C: a small bubble with a ring that morphs into a Slot column on hover.
struct MorphBubble: View {
  let model: PreviewModel
  let actions: PreviewController
  @Namespace private var ns

  var body: some View {
    GlassEffectContainer(spacing: 14) {
      HStack(alignment: .bottom, spacing: 10) {
        if model.hovering {
          VStack(spacing: 8) {
            IconButton(symbol: "xmark", help: "Discard") { actions.discard() }
              .glassEffectID("x", in: ns)
            IconButton(symbol: "doc.on.doc", help: "Copy (⌘C)") { actions.copy() }
              .glassEffectID("copy", in: ns)
            ForEach(0..<5, id: \.self) { i in
              SlotButton(index: i, actions: actions).glassEffectID("slot\(i)", in: ns)
            }
          }
        }
        Thumb(model: model, actions: actions, size: CGSize(width: 150, height: 100), radius: 14)
          .overlay(alignment: .topTrailing) {
            Circle().trim(from: 0, to: model.fraction)
              .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
              .rotationEffect(.degrees(-90))
              .frame(width: 18, height: 18)
              .padding(7)
              .shadow(radius: 2)
              .opacity(model.hovering ? 0 : 1)
          }
          .padding(5)
          .glassEffect(in: RoundedRectangle(cornerRadius: 19))
          .glassEffectID("thumb", in: ns)
      }
    }
    .animation(.bouncy(duration: 0.35), value: model.hovering)
    .fixedSize()
  }
}
