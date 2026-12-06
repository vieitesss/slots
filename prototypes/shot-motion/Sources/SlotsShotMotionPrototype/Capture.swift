// PROTOTYPE: throwaway. Direct-crosshair capture (as settled in issue #7), trimmed to what the motion needs.
import AppKit
import ScreenCaptureKit

struct Oops: Error { let msg: String }

struct WinInfo {
  let id: CGWindowID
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
      return WinInfo(id: id, frame: CGRect(x: cg.minX, y: ph - cg.maxY, width: cg.width, height: cg.height), cgFrame: cg)
    }
  }

  /// A drawn stand-in when Screen Recording is not granted.
  static func fake(_ size: CGSize, scale: CGFloat) -> CGImage {
    let w = max(1, Int(size.width * scale)), h = max(1, Int(size.height * scale))
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let colors = [NSColor.systemIndigo.cgColor, NSColor.systemTeal.cgColor] as CFArray
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: w, y: h), options: [])
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.85).cgColor)
    for i in 0..<6 {
      ctx.fill(CGRect(x: CGFloat(w) * 0.08, y: CGFloat(h) * (0.12 + CGFloat(i) * 0.13), width: CGFloat(w) * (0.4 + CGFloat(i % 3) * 0.15), height: CGFloat(h) * 0.06))
    }
    return ctx.makeImage()!
  }
}

@MainActor final class CaptureSession {
  enum Target { case region(CGRect), window(WinInfo), screen(NSScreen) }

  static var active: CaptureSession?

  var windowMode = false
  var mouse = NSEvent.mouseLocation
  var dragStart: CGPoint?
  var dragNow: CGPoint?
  var hover: WinInfo?
  var windows: [WinInfo] = []
  var overlays: [Overlay] = []
  var finished = false
  let completion: (Shot?) -> Void

  init(completion: @escaping (Shot?) -> Void) { self.completion = completion }

  static func start(completion: @escaping (Shot?) -> Void) {
    guard active == nil else { return }
    let s = CaptureSession(completion: completion)
    active = s
    s.windows = Grab.windows()
    s.overlays = NSScreen.screens.map { Overlay(session: s, screen: $0) }
    s.updateHover()
    for o in s.overlays { o.panel.orderFrontRegardless() }
    NSApp.activate()
    (s.overlays.first { NSMouseInRect(s.mouse, $0.screen.frame, false) } ?? s.overlays.first)?.panel.makeKey()
    s.refresh()
  }

  func screen(at p: CGPoint) -> NSScreen? { NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } }

  var selection: CGRect? {
    guard let a = dragStart, let b = dragNow else { return nil }
    var r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    if let s = screen(at: a) { r = r.intersection(s.frame) }
    return CGRect(x: r.minX.rounded(), y: r.minY.rounded(), width: r.width.rounded(), height: r.height.rounded())
  }

  var highlight: CGRect? {
    if dragStart != nil { return selection }
    return windowMode ? hover?.frame : nil
  }

  func updateHover() {
    let cg = CGPoint(x: mouse.x, y: Grab.primaryHeight - mouse.y)
    hover = windows.first { $0.cgFrame.contains(cg) }
  }

  func moved(_ p: CGPoint) { mouse = p; updateHover(); refresh() }
  func down(_ p: CGPoint) { mouse = p; if !windowMode { dragStart = p; dragNow = p }; refresh() }
  func dragged(_ p: CGPoint) { mouse = p; if dragStart != nil { dragNow = p }; refresh() }

  func up(_ p: CGPoint) {
    mouse = p
    if !windowMode, let r = selection, r.width >= 4, r.height >= 4 { finish(.region(r)) }
    else if let w = hover { finish(.window(w)) }
    else { dragStart = nil; dragNow = nil }
    refresh()
  }

  func key(_ e: NSEvent) {
    switch e.keyCode {
    case 53: cancel(); return
    case 49: windowMode.toggle()
    case 36, 76: if let s = screen(at: mouse) { finish(.screen(s)) }
    default: if e.charactersIgnoringModifiers?.lowercased() == "f", let s = screen(at: mouse) { finish(.screen(s)) }
    }
    refresh()
  }

  func refresh() { overlays.forEach { $0.view.needsDisplay = true } }

  func close() {
    overlays.forEach { $0.panel.orderOut(nil) }
    overlays = []
    CaptureSession.active = nil
  }

  func cancel() {
    guard !finished else { return }
    finished = true
    close()
    completion(nil)
  }

  /// The overlay stays up until the image is in hand, so the Shot can take over the exact spot it came from.
  func finish(_ t: Target) {
    guard !finished else { return }
    finished = true
    Task {
      do { completion(try await grab(t)) } catch { log("capture failed: \(error)"); completion(nil) }
      close()
    }
  }

  private func grab(_ t: Target) async throws -> Shot {
    switch t {
    case .region(let r):
      guard let screen = screen(at: CGPoint(x: r.midX, y: r.midY)) ?? NSScreen.main else { throw Oops(msg: "no screen") }
      return Shot(image: try await Grab.region(r, on: screen), scale: screen.backingScaleFactor, origin: r, screen: screen)
    case .screen(let screen):
      return Shot(image: try await Grab.region(screen.frame, on: screen), scale: screen.backingScaleFactor, origin: screen.frame, screen: screen)
    case .window(let w):
      let (img, scale) = try await Grab.window(w.id)
      let screen = screen(at: CGPoint(x: w.frame.midX, y: w.frame.midY)) ?? NSScreen.main!
      return Shot(image: img, scale: scale, origin: w.frame, screen: screen)
    }
  }
}

@MainActor final class Overlay {
  let screen: NSScreen
  let panel: KeyPanel
  let view: OverlayView

  init(session: CaptureSession, screen: NSScreen) {
    self.screen = screen
    panel = makePanel(screen.frame)
    panel.level = .screenSaver
    panel.acceptsMouseMovedEvents = true
    view = OverlayView(session: session, screen: screen)
    view.frame = CGRect(origin: .zero, size: screen.frame.size)
    panel.contentView = view
    panel.makeFirstResponder(view)
  }
}

final class OverlayView: NSView {
  unowned let session: CaptureSession
  let screen: NSScreen

  init(session: CaptureSession, screen: NSScreen) {
    self.session = session
    self.screen = screen
    super.init(frame: .zero)
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate], owner: self))
  }
  required init?(coder: NSCoder) { fatalError() }

  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
  override func mouseMoved(with event: NSEvent) { NSCursor.crosshair.set(); session.moved(NSEvent.mouseLocation) }
  override func mouseDown(with event: NSEvent) { window?.makeKey(); session.down(NSEvent.mouseLocation) }
  override func mouseDragged(with event: NSEvent) { session.dragged(NSEvent.mouseLocation) }
  override func mouseUp(with event: NSEvent) { session.up(NSEvent.mouseLocation) }
  override func keyDown(with event: NSEvent) { session.key(event) }

  override func draw(_ dirtyRect: NSRect) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    let o = screen.frame.origin
    let hole = session.highlight.map { $0.offsetBy(dx: -o.x, dy: -o.y).intersection(bounds) }.flatMap { $0.isNull ? nil : $0 }
    ctx.setFillColor(NSColor.black.withAlphaComponent(0.22).cgColor)
    ctx.addRect(bounds)
    if let hole { ctx.addRect(hole) }
    ctx.fillPath(using: .evenOdd)
    if let hole {
      ctx.setStrokeColor(NSColor.white.cgColor)
      ctx.setLineWidth(1.5)
      ctx.stroke(hole.insetBy(dx: 0.75, dy: 0.75))
    }
    // Full-screen dashed guide lines through the pointer.
    guard session.dragStart == nil, !session.windowMode, NSMouseInRect(session.mouse, screen.frame, false) else { return }
    let p = CGPoint(x: session.mouse.x - o.x, y: session.mouse.y - o.y)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.75).cgColor)
    ctx.setLineWidth(1)
    ctx.setLineDash(phase: 0, lengths: [5, 4])
    ctx.strokeLineSegments(between: [CGPoint(x: p.x, y: 0), CGPoint(x: p.x, y: bounds.height),
                                     CGPoint(x: 0, y: p.y), CGPoint(x: bounds.width, y: p.y)])
  }
}
