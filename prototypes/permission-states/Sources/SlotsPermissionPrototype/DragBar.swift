// PROTOTYPE: throwaway. The drag-to-grant bar that sits next to the real System Settings window.
// The drag carries only a string, so a drop never changes the real Screen Recording list. Ending a drag over the
// Settings window counts as a drop; the scaffold decides whether it "takes" or stalls.
import AppKit
import SwiftUI

@MainActor final class DragBar {
  static let shared = DragBar()
  var panel: GlassPanel?
  var timer: Timer?
  var settingsFrame: CGRect?
  var seenSettings = false
  var misses = 0
  var dropToken = 0

  func show() {
    let store = Store.shared
    store.barUp = true
    store.barState = .waiting
    seenSettings = false
    misses = 0
    rebuild()
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { _ in
      MainActor.assumeIsolated { DragBar.shared.track() }
    }
    store.note("Drag bar up")
  }

  func rebuild() {
    panel?.orderOut(nil)
    let p = makePanel(keyable: false)
    p.level = .floating
    p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    _ = host(content(), in: p)
    panel = p
    track()
    p.orderFrontRegardless()
  }

  func content() -> AnyView {
    switch Store.shared.variant(.bar) {
    case .A: AnyView(BarStrip())
    case .B: AnyView(BarSideTab())
    case .C: AnyView(BarChip())
    }
  }

  func close() {
    timer?.invalidate()
    timer = nil
    panel?.orderOut(nil)
    panel = nil
    Store.shared.barUp = false
    Store.shared.note("Drag bar closed")
  }

  func track() {
    guard let p = panel, let size = p.contentView?.fittingSize else { return }
    let found = DragBar.findSettingsWindow()
    if let found { settingsFrame = found; seenSettings = true; misses = 0 } else if seenSettings {
      misses += 1
      if misses > 30, !Store.shared.isOn(Store.shared.grantFor) { close(); Store.shared.note("Settings closed: drag bar closed"); return }
    }
    let target = place(size, near: found)
    if p.frame != target { p.setFrame(target, display: true) }
  }

  func place(_ size: CGSize, near s: CGRect?) -> CGRect {
    let vf = NSScreen.main!.visibleFrame
    guard let s else {
      return CGRect(x: vf.midX - size.width / 2, y: vf.minY + 120, width: size.width, height: size.height)
    }
    let screen = NSScreen.screens.first { $0.frame.intersects(s) }?.visibleFrame ?? vf
    switch Store.shared.variant(.bar) {
    case .A:
      // Under the window, centred on the list; inside its bottom edge if there is no room.
      let x = s.midX - size.width / 2
      let below = s.minY - size.height + 4
      let y = below >= screen.minY ? below : s.minY + 12
      return CGRect(x: x, y: y, width: size.width, height: size.height)
    case .B:
      // Beside the window, level with the top of the list; left side if the right has no room.
      let right = s.maxX - 4
      let x = right + size.width <= screen.maxX ? right : s.minX - size.width + 4
      return CGRect(x: x, y: s.maxY - 130 - size.height, width: size.width, height: size.height)
    case .C:
      // Inside the window, over the bottom of the list (right of the sidebar).
      let sidebar = min(250, s.width * 0.3)
      let x = s.minX + sidebar + (s.width - sidebar - size.width) / 2
      return CGRect(x: x, y: s.minY + 18, width: size.width, height: size.height)
    }
  }

  /// Same as the libraries in the research: CGWindowListCopyWindowInfo needs no permission for bounds.
  static func findSettingsWindow() -> CGRect? {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first,
          let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return nil }
    let primary = NSScreen.screens.first!.frame.height
    var best: CGRect?
    for w in list {
      guard (w[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier,
            (w[kCGWindowLayer as String] as? Int) == 0,
            ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0,
            let b = w[kCGWindowBounds as String] as? [String: CGFloat],
            let x = b["X"], let y = b["Y"], let wd = b["Width"], let h = b["Height"], wd > 320, h > 240
      else { continue }
      let r = CGRect(x: x, y: primary - y - h, width: wd, height: h)
      if best == nil || r.width * r.height > best!.width * best!.height { best = r }
    }
    return best
  }

  func dragEnded(at point: CGPoint) {
    let store = Store.shared
    guard let s = settingsFrame, s.contains(point), !store.isOn(store.grantFor) else {
      store.note("Drag ended outside System Settings")
      return
    }
    store.barState = .checking
    store.note("Dropped on System Settings: checking \(store.grantFor.title)")
    dropToken += 1
    let t = dropToken
    if store.dropTakes {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { if t == self.dropToken { Flow.grant() } }
    } else {
      DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
        if t == self.dropToken, store.barState == .checking { store.barState = .stalled; store.note("No grant after 5 s: stalled") }
      }
    }
  }
}

// MARK: - The draggable icon

struct DraggableIcon: View {
  var size: CGFloat

  var body: some View {
    PlaceholderAppIcon(size: size)
      .overlay(DragSource(size: size))
      .help("Drag into the Screen Recording list")
  }
}

struct DragSource: NSViewRepresentable {
  var size: CGFloat
  func makeNSView(context: Context) -> DragSourceView { DragSourceView(size: size) }
  func updateNSView(_ v: DragSourceView, context: Context) {}
}

final class DragSourceView: NSView, NSDraggingSource {
  let size: CGFloat
  var downAt: NSPoint?

  init(size: CGFloat) { self.size = size; super.init(frame: .zero) }
  required init?(coder: NSCoder) { fatalError() }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
  override func mouseDown(with e: NSEvent) { downAt = e.locationInWindow; NSCursor.closedHand.push() }
  override func mouseUp(with e: NSEvent) { downAt = nil; NSCursor.pop() }

  override func mouseDragged(with e: NSEvent) {
    guard let d = downAt, hypot(e.locationInWindow.x - d.x, e.locationInWindow.y - d.y) > 4 else { return }
    downAt = nil
    NSCursor.pop()
    let item = NSPasteboardItem()
    item.setString("Slots prototype: not a real app bundle", forType: .string)
    let drag = NSDraggingItem(pasteboardWriter: item)
    let img = MainActor.assumeIsolated { placeholderIconImage(size) }
    drag.setDraggingFrame(bounds, contents: img)
    let session = beginDraggingSession(with: [drag], event: e, source: self)
    session.animatesToStartingPositionsOnCancelOrFail = false
  }

  func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

  func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
    MainActor.assumeIsolated { DragBar.shared.dragEnded(at: screenPoint) }
  }
}

// MARK: - Shared state copy

@MainActor struct BarText {
  static func title(_ s: BarState) -> String {
    switch s {
    case .waiting: "Drag Slots into the list"
    case .checking: "Checking…"
    case .stalled: "Not showing up yet"
    case .granted: "\(Store.shared.grantFor.title) is on"
    }
  }

  static func detail(_ s: BarState) -> String {
    switch s {
    case .waiting: "…or turn it on if it's already there."
    case .checking: "Approve with Touch ID or your password if asked."
    case .stalled: "Select Slots, click −, then drag it in again."
    case .granted: "You can close System Settings."
    }
  }
}

struct StateIcon: View {
  let size: CGFloat
  private var store: Store { .shared }

  var body: some View {
    ZStack {
      if store.barState == .granted {
        Image(systemName: "checkmark.circle.fill")
          .font(.system(size: size * 0.8)).foregroundStyle(.white, .green)
          .transition(.scale.combined(with: .opacity))
      } else {
        DraggableIcon(size: size)
          .opacity(store.barState == .checking ? 0.5 : 1)
          .transition(.scale.combined(with: .opacity))
      }
    }
    .frame(width: size, height: size)
    .animation(.spring(duration: 0.35, bounce: 0.4), value: store.barState)
  }
}

struct CloseX: View {
  var body: some View {
    Button { DragBar.shared.close() } label: {
      Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 18, height: 18)
    }.buttonStyle(.plain)
  }
}

// MARK: - A: Strip under the window

struct BarStrip: View {
  private var store: Store { .shared }

  var body: some View {
    let s = store.barState
    HStack(spacing: 12) {
      StateIcon(size: 34)
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 6) {
          if s == .checking { ProgressView().controlSize(.mini) }
          Text(BarText.title(s)).font(.callout.weight(.semibold))
          if s == .waiting { Image(systemName: "arrow.up").font(.caption.weight(.bold)).foregroundStyle(.secondary) }
        }
        Text(BarText.detail(s)).font(.caption).foregroundStyle(s == .stalled ? .orange : .secondary)
      }
      Spacer(minLength: 8)
      CloseX()
    }
    .padding(.horizontal, 14).padding(.vertical, 9)
    .frame(width: 400)
    .glassEffect(in: Capsule())
    .padding(10)
    .animation(.easeOut(duration: 0.2), value: s)
  }
}

// MARK: - B: Side tab

struct BarSideTab: View {
  private var store: Store { .shared }

  var body: some View {
    let s = store.barState
    VStack(spacing: 10) {
      HStack(spacing: 2) {
        if s == .waiting {
          Image(systemName: "chevron.left.2").font(.callout.weight(.bold)).foregroundStyle(.secondary)
            .phaseAnimator([false, true]) { v, on in v.offset(x: on ? -5 : 2) } animation: { _ in .easeInOut(duration: 0.7) }
        }
        StateIcon(size: 58)
      }
      VStack(spacing: 3) {
        if s == .checking { ProgressView().controlSize(.small) }
        Text(BarText.title(s)).font(.callout.weight(.semibold)).multilineTextAlignment(.center)
        Text(BarText.detail(s)).font(.caption).foregroundStyle(s == .stalled ? .orange : .secondary)
          .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(width: 128)
    .padding(.vertical, 16).padding(.horizontal, 10)
    .overlay(alignment: .topTrailing) { CloseX().padding(6) }
    .glassEffect(in: RoundedRectangle(cornerRadius: 22))
    .padding(10)
    .animation(.easeOut(duration: 0.2), value: s)
  }
}

// MARK: - C: Chip over the list

struct BarChip: View {
  private var store: Store { .shared }

  var body: some View {
    let s = store.barState
    HStack(spacing: 10) {
      ZStack(alignment: .top) {
        StateIcon(size: 30)
        if s == .waiting {
          Image(systemName: "arrow.up").font(.system(size: 10, weight: .heavy)).foregroundStyle(Color.accentColor)
            .phaseAnimator([false, true]) { v, on in v.offset(y: on ? -14 : -9) } animation: { _ in .easeInOut(duration: 0.6) }
        }
      }
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 5) {
          if s == .checking { ProgressView().controlSize(.mini) }
          Text(s == .waiting ? "Drag me into the list" : BarText.title(s)).font(.callout.weight(.semibold))
        }
        Text(s == .waiting ? "…or turn Slots on" : BarText.detail(s)).font(.caption).foregroundStyle(s == .stalled ? .orange : .secondary)
      }
      CloseX()
    }
    .padding(.leading, 8).padding(.trailing, 10).padding(.vertical, 7)
    .glassEffect(.regular.tint(.accentColor.opacity(0.12)), in: Capsule())
    .padding(8)
    .fixedSize()
    .animation(.easeOut(duration: 0.2), value: s)
  }
}
