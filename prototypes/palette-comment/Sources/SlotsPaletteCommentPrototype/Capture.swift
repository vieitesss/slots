// PROTOTYPE: throwaway. Copied from the capture-flow prototype; only the direct-crosshair path (variant B) is used.
import AppKit
import ScreenCaptureKit
import SwiftUI

struct Oops: Error { let msg: String }

struct WinInfo {
  let id: CGWindowID
  let owner: String
  /// Global AppKit coordinates (bottom-left origin).
  let frame: CGRect
  /// Global CoreGraphics coordinates (top-left origin of the primary display).
  let cgFrame: CGRect
}

@MainActor enum Grab {
  static var primaryHeight: CGFloat { NSScreen.screens[0].frame.height }

  static func displayID(_ screen: NSScreen) -> CGDirectDisplayID {
    screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! CGDirectDisplayID
  }

  static func content() async throws -> SCShareableContent {
    try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
  }

  /// `rect` is global AppKit coordinates. Our own windows are excluded.
  static func region(_ rect: CGRect, on screen: NSScreen) async throws -> CGImage {
    let c = try await content()
    guard let d = c.displays.first(where: { $0.displayID == displayID(screen) }) else { throw Oops(msg: "no display") }
    let me = c.applications.filter { $0.processID == getpid() }
    let filter = SCContentFilter(display: d, excludingApplications: me, exceptingWindows: [])
    let cfg = SCStreamConfiguration()
    cfg.sourceRect = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    let s = screen.backingScaleFactor
    cfg.width = Int(rect.width * s)
    cfg.height = Int(rect.height * s)
    cfg.showsCursor = false
    cfg.captureResolution = .best
    return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
  }

  static func window(_ id: CGWindowID) async throws -> (CGImage, CGFloat) {
    let c = try await content()
    guard let w = c.windows.first(where: { $0.windowID == id }) else { throw Oops(msg: "no window") }
    let filter = SCContentFilter(desktopIndependentWindow: w)
    let s = CGFloat(filter.pointPixelScale)
    let cfg = SCStreamConfiguration()
    cfg.width = Int(filter.contentRect.width * s)
    cfg.height = Int(filter.contentRect.height * s)
    cfg.showsCursor = false
    cfg.captureResolution = .best
    return (try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg), s)
  }

  /// Front-to-back list of ordinary windows of other apps.
  static func windows() -> [WinInfo] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    let ph = primaryHeight
    return list.compactMap { d in
      guard (d[kCGWindowLayer as String] as? Int) == 0,
            (d[kCGWindowOwnerPID as String] as? pid_t) != getpid(),
            (d[kCGWindowAlpha as String] as? Double ?? 1) > 0,
            let b = d[kCGWindowBounds as String] as? NSDictionary,
            let cg = CGRect(dictionaryRepresentation: b), cg.width > 40, cg.height > 40,
            let id = d[kCGWindowNumber as String] as? CGWindowID
      else { return nil }
      let ns = CGRect(x: cg.minX, y: ph - cg.maxY, width: cg.width, height: cg.height)
      return WinInfo(id: id, owner: d[kCGWindowOwnerName as String] as? String ?? "Window", frame: ns, cgFrame: cg)
    }
  }
}

@MainActor @Observable final class CaptureSession {
  enum Mode: String, CaseIterable { case region = "Region", window = "Window", fullScreen = "Full Screen" }
  enum Target { case region(CGRect), window(WinInfo), screen(NSScreen) }

  static var active: CaptureSession?

  let variant: Variant
  var mode: Mode = .region
  var mouse = NSEvent.mouseLocation
  /// The app that was frontmost before capture; it gets focus back when capture ends.
  var previous: NSRunningApplication?
  var dragStart: CGPoint?
  var dragNow: CGPoint?
  var hover: WinInfo?
  @ObservationIgnored var windows: [WinInfo] = []
  @ObservationIgnored var frozen: [CGDirectDisplayID: CGImage] = [:]
  @ObservationIgnored var overlays: [Overlay] = []
  @ObservationIgnored var finished = false
  @ObservationIgnored let completion: (Shot?) -> Void

  init(variant: Variant, completion: @escaping (Shot?) -> Void) {
    self.variant = variant
    self.completion = completion
  }

  static func start(completion: @escaping (Shot?) -> Void) {
    guard active == nil else { return }
    let s = CaptureSession(variant: .B, completion: completion)
    active = s
    Task { await s.begin() }
  }

  func begin() async {
    windows = Grab.windows()
    if variant == .C {
      for screen in NSScreen.screens {
        do { frozen[Grab.displayID(screen)] = try await Grab.region(screen.frame, on: screen) } catch { log("freeze failed: \(error)") }
      }
    }
    overlays = NSScreen.screens.map { Overlay(session: self, screen: $0) }
    updateHover()
    for o in overlays { o.panel.orderFrontRegardless() }
    // Only the active app owns the cursor: without activating, the app under the overlay can put the arrow back.
    previous = NSWorkspace.shared.frontmostApplication
    NSApp.activate()
    (overlays.first { NSMouseInRect(mouse, $0.screen.frame, false) } ?? overlays.first)?.panel.makeKey()
    NSCursor.hide()
    refresh()
  }

  func screen(at p: CGPoint) -> NSScreen? { NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } }

  var selection: CGRect? {
    guard let a = dragStart, let b = dragNow else { return nil }
    var r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    if let s = screen(at: a) { r = r.intersection(s.frame) }
    return CGRect(x: r.minX.rounded(), y: r.minY.rounded(), width: r.width.rounded(), height: r.height.rounded())
  }

  /// The rect cut out of the dim, global coordinates.
  var highlight: CGRect? {
    if let s = selection, dragStart != nil { return s }
    switch mode {
    case .region: return nil
    case .window: return hover?.frame
    case .fullScreen: return screen(at: mouse)?.frame
    }
  }

  /// B and C: a click without a drag captures the window under the cursor, so hint it.
  var hoverOutline: CGRect? { (mode == .region && variant != .A && dragStart == nil) ? hover?.frame : nil }

  func updateHover() {
    let cg = CGPoint(x: mouse.x, y: Grab.primaryHeight - mouse.y)
    hover = windows.first { $0.cgFrame.contains(cg) }
  }

  func moved(_ p: CGPoint) { mouse = p; updateHover(); refresh() }

  func down(_ p: CGPoint) {
    mouse = p
    if mode == .region { dragStart = p; dragNow = p }
    refresh()
  }

  func dragged(_ p: CGPoint) {
    mouse = p
    if dragStart != nil { dragNow = p }
    refresh()
  }

  func up(_ p: CGPoint) {
    mouse = p
    switch mode {
    case .region:
      if let r = selection, r.width >= 4, r.height >= 4 { finish(.region(r)) }
      else if variant != .A, let w = hover { finish(.window(w)) }
      else { dragStart = nil; dragNow = nil }
    case .window:
      if let w = hover { finish(.window(w)) }
    case .fullScreen:
      if let s = screen(at: p) { finish(.screen(s)) }
    }
    refresh()
  }

  func key(_ e: NSEvent) {
    switch e.keyCode {
    case 53: cancel(); return
    case 49: mode = mode == .window ? .region : .window
    case 36, 76:
      if variant != .A || mode == .fullScreen, let s = screen(at: mouse) { finish(.screen(s)) }
    default:
      switch e.charactersIgnoringModifiers?.lowercased() {
      case "r": mode = .region
      case "w": mode = .window
      case "f":
        if variant == .A { mode = .fullScreen } else if let s = screen(at: mouse) { finish(.screen(s)) }
      default: break
      }
    }
    refresh()
  }

  func captureFullScreenUnderMouse() {
    if let s = screen(at: mouse) { finish(.screen(s)) }
  }

  func refresh() { overlays.forEach { $0.refresh() } }

  func close() {
    overlays.forEach { $0.panel.orderOut(nil) }
    overlays = []
    CaptureSession.active = nil
    NSCursor.unhide()
    // Give the app back before grabbing, so a captured window draws as active.
    if let previous, previous != NSRunningApplication.current { previous.activate() }
  }

  func cancel() {
    guard !finished else { return }
    finished = true
    close()
    completion(nil)
  }

  func finish(_ t: Target) {
    guard !finished else { return }
    finished = true
    close()
    Task {
      try? await Task.sleep(for: .milliseconds(120))
      do { completion(try await grab(t)) } catch { log("capture failed: \(error)"); completion(nil) }
    }
  }

  private func grab(_ t: Target) async throws -> Shot {
    switch t {
    case .region(let r):
      guard let screen = screen(at: CGPoint(x: r.midX, y: r.midY)) ?? NSScreen.main else { throw Oops(msg: "no screen") }
      return try await grabRect(r, on: screen)
    case .screen(let screen):
      return try await grabRect(screen.frame, on: screen)
    case .window(let w):
      let (img, scale) = try await Grab.window(w.id)
      let sid = screen(at: CGPoint(x: w.frame.midX, y: w.frame.midY)).map(Grab.displayID) ?? CGMainDisplayID()
      return Shot(image: img, scale: scale, screenFrame: w.frame, screenID: sid)
    }
  }

  private func grabRect(_ r: CGRect, on screen: NSScreen) async throws -> Shot {
    let s = screen.backingScaleFactor
    let img: CGImage
    if let f = frozen[Grab.displayID(screen)] {
      let px = CGRect(x: (r.minX - screen.frame.minX) * s, y: (screen.frame.maxY - r.maxY) * s, width: r.width * s, height: r.height * s).integral
      guard let c = f.cropping(to: px) else { throw Oops(msg: "crop failed") }
      img = c
    } else {
      img = try await Grab.region(r, on: screen)
    }
    return Shot(image: img, scale: s, screenFrame: r, screenID: Grab.displayID(screen))
  }
}

// MARK: - Overlay, one per display

@MainActor final class Overlay {
  let screen: NSScreen
  let panel: KeyPanel
  let view: OverlayView
  let chip: PassthroughHostingView<CaptureChip>
  unowned let session: CaptureSession

  init(session: CaptureSession, screen: NSScreen) {
    self.session = session
    self.screen = screen
    panel = makePanel(screen.frame)
    panel.level = .screenSaver
    panel.ignoresMouseEvents = false
    panel.acceptsMouseMovedEvents = true
    view = OverlayView(session: session, screen: screen)
    view.frame = CGRect(origin: .zero, size: screen.frame.size)
    panel.contentView = view
    chip = PassthroughHostingView(rootView: CaptureChip(session: session))
    view.addSubview(chip)
    if session.variant == .A {
      let bar = NSHostingView(rootView: ModeBar(session: session))
      bar.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(bar)
      NSLayoutConstraint.activate([
        bar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        bar.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -90),
      ])
    }
    panel.makeFirstResponder(view)
  }

  func refresh() {
    view.needsDisplay = true
    let on = NSMouseInRect(session.mouse, screen.frame, false)
    chip.isHidden = !on
    guard on else { return }
    let size = chip.fittingSize
    let local = CGPoint(x: session.mouse.x - screen.frame.minX, y: session.mouse.y - screen.frame.minY)
    var o = CGPoint(x: local.x + 18, y: local.y - size.height - 18)
    if o.x + size.width > view.bounds.width - 8 { o.x = local.x - size.width - 18 }
    if o.y < 8 { o.y = local.y + 18 }
    chip.frame = CGRect(origin: o, size: size)
  }
}

final class OverlayView: NSView {
  unowned let session: CaptureSession
  let screen: NSScreen

  init(session: CaptureSession, screen: NSScreen) {
    self.session = session
    self.screen = screen
    super.init(frame: .zero)
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
  }
  required init?(coder: NSCoder) { fatalError() }

  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseMoved(with event: NSEvent) { session.moved(NSEvent.mouseLocation) }
  override func mouseDown(with event: NSEvent) { window?.makeKey(); session.down(NSEvent.mouseLocation) }
  override func mouseDragged(with event: NSEvent) { session.dragged(NSEvent.mouseLocation) }
  override func mouseUp(with event: NSEvent) { session.up(NSEvent.mouseLocation) }
  override func keyDown(with event: NSEvent) { session.key(event) }

  override func draw(_ dirtyRect: NSRect) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    let origin = screen.frame.origin
    func local(_ r: CGRect) -> CGRect { r.offsetBy(dx: -origin.x, dy: -origin.y).intersection(bounds) }
    let frozen = session.frozen[Grab.displayID(screen)]
    if let frozen { ctx.draw(frozen, in: bounds) }

    let hole = session.highlight.map(local).flatMap { $0.isNull ? nil : $0 }
    ctx.setFillColor(NSColor.black.withAlphaComponent(frozen == nil ? 0.22 : 0.32).cgColor)
    ctx.addRect(bounds)
    if let hole { ctx.addRect(hole) }
    ctx.fillPath(using: .evenOdd)
    if let hole {
      if session.mode != .region {
        ctx.setFillColor(NSColor.systemBlue.withAlphaComponent(0.18).cgColor)
        ctx.fill(hole)
      }
      ctx.setStrokeColor(NSColor.white.cgColor)
      ctx.setLineWidth(1.5)
      ctx.stroke(hole.insetBy(dx: 0.75, dy: 0.75))
    }
    if let o = session.hoverOutline.map(local), !o.isNull {
      ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.7).cgColor)
      ctx.setLineWidth(1)
      ctx.setLineDash(phase: 0, lengths: [6, 4])
      ctx.stroke(o.insetBy(dx: 1, dy: 1))
      ctx.setLineDash(phase: 0, lengths: [])
    }
    guard NSMouseInRect(session.mouse, screen.frame, false) else { return }
    let p = pointer
    if session.mode == .region { drawGuides(ctx, p) }
    if let frozen, session.mode == .region { drawLoupe(ctx, frozen) }
    drawCross(ctx, p)
  }

  /// The pointer in view coordinates, on the centre of a device pixel. Guides and cross share it, so they always meet.
  private var pointer: CGPoint {
    let s = screen.backingScaleFactor
    func snap(_ v: CGFloat) -> CGFloat { ((v * s).rounded(.down) + 0.5) / s }
    return CGPoint(x: snap(session.mouse.x - screen.frame.minX), y: snap(session.mouse.y - screen.frame.minY))
  }

  /// Stands in for the system cursor, which is hidden during capture: a solid black + with a hairline light edge, so it still shows on dark content.
  /// Widths are odd device pixels around a pixel-centred point, so the + stays crisp and the guides run through its middle.
  private func drawCross(_ ctx: CGContext, _ p: CGPoint) {
    let arm: CGFloat = 9, px = 1 / screen.backingScaleFactor
    ctx.saveGState()
    ctx.setLineCap(.square)
    for (color, width) in [(NSColor.white.withAlphaComponent(0.55), 5 * px), (NSColor.black, 3 * px)] {
      ctx.setStrokeColor(color.cgColor)
      ctx.setLineWidth(width)
      ctx.move(to: CGPoint(x: p.x - arm, y: p.y)); ctx.addLine(to: CGPoint(x: p.x + arm, y: p.y))
      ctx.move(to: CGPoint(x: p.x, y: p.y - arm)); ctx.addLine(to: CGPoint(x: p.x, y: p.y + arm))
      ctx.strokePath()
    }
    ctx.restoreGState()
  }

  /// Full-screen dashed lines through the pointer. White and black dashes alternate, so they show on any background.
  private func drawGuides(_ ctx: CGContext, _ p: CGPoint) {
    ctx.saveGState()
    ctx.setLineWidth(1 / screen.backingScaleFactor)
    for (color, phase) in [(NSColor.white, 0.0), (NSColor.black, 5.0)] {
      ctx.setStrokeColor(color.withAlphaComponent(0.75).cgColor)
      ctx.setLineDash(phase: phase, lengths: [5, 5])
      ctx.move(to: CGPoint(x: bounds.minX, y: p.y)); ctx.addLine(to: CGPoint(x: bounds.maxX, y: p.y))
      ctx.move(to: CGPoint(x: p.x, y: bounds.minY)); ctx.addLine(to: CGPoint(x: p.x, y: bounds.maxY))
      ctx.strokePath()
    }
    ctx.restoreGState()
  }

  /// Variant C: magnified pixels around the cursor, read from the frozen frame.
  private func drawLoupe(_ ctx: CGContext, _ img: CGImage) {
    let s = screen.backingScaleFactor
    let p = CGPoint(x: session.mouse.x - screen.frame.minX, y: session.mouse.y - screen.frame.minY)
    let px = CGPoint(x: p.x * s, y: (bounds.height - p.y) * s)
    let n: CGFloat = 21
    guard let crop = img.cropping(to: CGRect(x: px.x - n / 2, y: px.y - n / 2, width: n, height: n).integral) else { return }
    let size: CGFloat = 126
    var dest = CGRect(x: p.x - size - 22, y: p.y + 22, width: size, height: size)
    if dest.minX < 8 { dest.origin.x = p.x + 22 }
    if dest.maxY > bounds.height - 8 { dest.origin.y = p.y - size - 22 }
    let path = CGPath(roundedRect: dest, cornerWidth: 18, cornerHeight: 18, transform: nil)
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.interpolationQuality = .none
    ctx.draw(crop, in: dest)
    let cell = size / n
    ctx.setStrokeColor(NSColor.systemRed.withAlphaComponent(0.9).cgColor)
    ctx.setLineWidth(1)
    ctx.stroke(CGRect(x: dest.midX - cell / 2, y: dest.midY - cell / 2, width: cell, height: cell))
    ctx.restoreGState()
    ctx.addPath(path)
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(2)
    ctx.strokePath()
  }
}

/// Follows the cursor: what a click or drag will do right now.
struct CaptureChip: View {
  let session: CaptureSession

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(primary).font(.system(size: 12, weight: .semibold)).monospacedDigit()
      if let hint { Text(hint).font(.system(size: 11)).foregroundStyle(.secondary) }
    }
    .padding(.horizontal, 10).padding(.vertical, 6)
    .glassEffect(in: RoundedRectangle(cornerRadius: 10))
    .fixedSize()
  }

  var primary: String {
    if session.dragStart != nil, let s = session.selection { return "\(Int(s.width)) × \(Int(s.height))" }
    switch session.mode {
    case .region:
      if session.variant != .A, let w = session.hover { return "Drag a region · click for \(w.owner)" }
      return "Drag a region"
    case .window: return session.hover.map { "Click: \($0.owner) window" } ?? "Hover a window"
    case .fullScreen: return "Click to capture this screen"
    }
  }

  var hint: String? {
    guard session.dragStart == nil else { return nil }
    return session.variant == .A ? "Esc cancels" : "Space: window · F: full screen · Esc"
  }
}

/// Variant A: a ⌘⇧5-style glass bar picks the mode first.
struct ModeBar: View {
  let session: CaptureSession

  var body: some View {
    GlassEffectContainer(spacing: 8) {
      HStack(spacing: 8) {
        ForEach(CaptureSession.Mode.allCases, id: \.self) { m in
          Button { session.mode = m; session.refresh() } label: {
            Label(m.rawValue, systemImage: icon(m)).padding(.horizontal, 4)
          }
          .buttonStyle(session.mode == m ? AnyPrimitiveButtonStyle(.glassProminent) : AnyPrimitiveButtonStyle(.glass))
          .controlSize(.large)
        }
        if session.mode == .fullScreen {
          Button("Capture") { session.captureFullScreenUnderMouse() }
            .buttonStyle(.glassProminent).controlSize(.large).tint(.green)
        }
        Button { session.cancel() } label: { Image(systemName: "xmark") }
          .buttonStyle(.glass).controlSize(.large)
      }
      .padding(10)
    }
    .fixedSize()
  }

  func icon(_ m: CaptureSession.Mode) -> String {
    switch m { case .region: "rectangle.dashed"; case .window: "macwindow"; case .fullScreen: "display" }
  }
}

struct AnyPrimitiveButtonStyle: PrimitiveButtonStyle {
  private let make: (Configuration) -> AnyView
  init<S: PrimitiveButtonStyle>(_ s: S) { make = { AnyView(s.makeBody(configuration: $0)) } }
  func makeBody(configuration: Configuration) -> some View { make(configuration) }
}
