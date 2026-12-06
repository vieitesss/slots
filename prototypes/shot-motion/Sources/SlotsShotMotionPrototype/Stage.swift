// PROTOTYPE: throwaway. The Shot's journey: capture, Preview, editor, and out. All state is in memory.
//
// One transparent panel covers the Shot's screen. The Shot is a single view that never changes hands:
// it is moved by `Flight` from rect to rect, so there is no swap between windows to hide.
import AppKit
import Observation
import SwiftUI

func log(_ s: String) { FileHandle.standardError.write(("[proto] " + s + "\n").data(using: .utf8)!) }

/// How the Shot moves. Each variant disagrees about what travels and how.
enum Motion: String, CaseIterable {
  case A, B, C, D
  var name: String {
    switch self {
    case .A: "Fade only: nothing travels"
    case .B: "Fly: the Shot travels alone"
    case .C: "Morph: the glass travels with it"
    case .D: "Arc: lift, curve, settle"
    }
  }
}

@MainActor @Observable final class Shot {
  let image: NSImage
  let cgImage: CGImage
  let pointSize: CGSize
  /// Where the Shot was on screen, global AppKit coordinates (bottom-left origin).
  let origin: CGRect
  let screen: NSScreen
  var comment = ""

  init(image: CGImage, scale: CGFloat, origin: CGRect, screen: NSScreen) {
    cgImage = image
    pointSize = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
    self.image = NSImage(cgImage: image, size: pointSize)
    self.origin = origin
    self.screen = screen
  }

  func copy() -> Shot { Shot(image: cgImage, scale: CGFloat(cgImage.width) / pointSize.width, origin: origin, screen: screen) }
}

@MainActor @Observable final class Stage {
  static let shared = Stage()
  enum Phase: String { case idle, toPreview, preview, toEditor, editor, leaving }
  enum Leave { case file(Int), discard }

  // Switcher choices, remembered between runs.
  var motion: Motion { didSet { UserDefaults.standard.set(motion.rawValue, forKey: "proto.motion") } }
  static let speeds: [Double] = [0.2, 0.5, 1, 1.5]
  var speed: Double { didSet { UserDefaults.standard.set(speed, forKey: "proto.speed") } }

  var phase = Phase.idle
  var shot: Shot?
  var screen: NSScreen = NSScreen.main!

  // The Shot's flight: it sits at `lerp(from, to, t)`.
  var from = CGRect.zero
  var to = CGRect.zero
  var t: CGFloat = 1
  var arc: CGFloat = 0
  var lift: CGFloat = 0
  var r0: CGFloat = 0
  var r1: CGFloat = 10
  var fade = false
  var shotAlpha: Double = 1

  /// One glass surface: the Preview card, then the editor sheet.
  var glassRect = CGRect.zero
  var glassRadius: CGFloat = 15
  var glassAlpha: Double = 0

  var toolsOn = false
  var commentOn = false
  var rowOn = false
  var hovering = false
  var remaining = Stage.timeout
  static let timeout = 5.0
  var destination = 0
  var tool = 1
  /// The editor sheet's frame, measured from its real layout so the morph lands exactly on it.
  var sheetFrame = CGRect.zero

  var slots = [Int](repeating: 0, count: 5)
  var names = ["Inbox", "Login bug", "Slot 3", "Onboarding redesign", "Slot 5"]
  var current = 0
  var lastAction = "Ready"
  var timings: [String] = []

  @ObservationIgnored var panel: KeyPanel?
  @ObservationIgnored var timer: Timer?
  @ObservationIgnored var started = Date()
  @ObservationIgnored var lastShot: Shot?
  @ObservationIgnored var onFiled: (() -> Void)?
  /// Bumped per Shot, so an interrupted Shot's completions never drive the next one.
  @ObservationIgnored var gen = 0
  /// Bumped to give the Shot's view a fresh identity; its onAppear runs `pending`.
  var flightID = 0
  @ObservationIgnored var pending: (() -> Void)?

  init() {
    let d = UserDefaults.standard
    motion = d.string(forKey: "proto.motion").flatMap(Motion.init) ?? .B
    speed = d.object(forKey: "proto.speed") as? Double ?? 1
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "--motion"), i + 1 < args.count, let m = Motion(rawValue: args[i + 1].uppercased()) { motion = m }
    if let i = args.firstIndex(of: "--speed"), i + 1 < args.count, let s = Double(args[i + 1]) { speed = s }
  }

  // MARK: Geometry, in the stage's coordinates (top-left origin of the Shot's screen)

  func local(_ r: CGRect) -> CGRect {
    let f = screen.frame
    return CGRect(x: r.minX - f.minX, y: f.maxY - r.maxY, width: r.width, height: r.height)
  }

  var visible: CGRect { local(screen.visibleFrame) }

  /// The Preview's image: fits 220×130, never enlarged past 2×, in the top-right corner of the visible area.
  var thumbRect: CGRect {
    guard let s = shot?.pointSize else { return .zero }
    let k = min(220 / s.width, 130 / s.height, 2)
    let w = (s.width * k).rounded(), h = (s.height * k).rounded()
    return CGRect(x: visible.maxX - 12 - 5 - w, y: visible.minY + 12 + 5, width: w, height: h)
  }

  var cardRect: CGRect { thumbRect.insetBy(dx: -5, dy: -5) }
  var chipsRect: CGRect { CGRect(x: cardRect.maxX - 190, y: cardRect.maxY, width: 190, height: 48) }

  /// Editor sizing from issue #10: shrink to fit, enlarge small Shots up to 3×, sheet at least 380 pt wide.
  var editorShotSize: CGSize {
    guard let s = shot?.pointSize else { return .zero }
    let maxW = visible.width - 2 * 98, maxH = visible.height - 24 - 202
    let fit = min(maxW / s.width, maxH / s.height)
    let grow = max(1, min(380 / s.width, 240 / s.height, 3))
    let k = min(fit, grow)
    return CGSize(width: (s.width * k).rounded(), height: (s.height * k).rounded())
  }

  var editorPane: CGFloat { max(editorShotSize.width, 380) }

  var editorShotRect: CGRect {
    let s = editorShotSize
    return CGRect(x: (visible.midX - s.width / 2).rounded(), y: visible.minY + 24 + 14, width: s.width, height: s.height)
  }

  /// The menu bar icon, where filed Shots go.
  var iconRect: CGRect {
    if let w = AppDelegate.shared?.status.button?.window, w.screen?.frame == screen.frame {
      let r = local(w.frame)
      return CGRect(x: r.midX - 9, y: r.midY - 9, width: 18, height: 18)
    }
    return CGRect(x: visible.maxX - 60, y: 4, width: 18, height: 18)
  }

  var fraction: Double { max(0, remaining / Self.timeout) }

  // MARK: Animation helpers

  func scaled(_ a: Animation, delay: Double = 0) -> Animation { a.speed(speed).delay(delay / speed) }

  func set(_ body: () -> Void) {
    var tx = Transaction()
    tx.disablesAnimations = true
    withTransaction(tx, body)
  }

  func animate(_ a: Animation, delay: Double = 0, _ body: () -> Void, done: (() -> Void)? = nil) {
    let g = gen
    withAnimation(scaled(a, delay: delay), completionCriteria: .logicallyComplete, body) { [self] in if g == gen { done?() } }
  }

  /// Moves the Shot from `a` to `b`. `alongside` animates with the same curve, so the glass can travel in step.
  func fly(_ a: CGRect, _ b: CGRect, r0: CGFloat, r1: CGFloat, arc: CGFloat = 0, lift: CGFloat = 0, fade: Bool = false,
           _ anim: Animation, alongside: (() -> Void)? = nil, done: @escaping () -> Void) {
    set {
      from = a; to = b; t = 0
      self.r0 = r0; self.r1 = r1; self.arc = arc; self.lift = lift; self.fade = fade
      shotAlpha = 1
    }
    afterCommit { [self] in animate(anim, { t = 1; alongside?() }, done: done) }
  }

  /// Runs `body` once the Shot's view has appeared with the state set so far, so animations start from what is on
  /// screen. Setting a value and animating it in the same turn lets SwiftUI merge the two and skip the start.
  func afterCommit(_ body: @escaping () -> Void) {
    let g = gen
    pending = { [self] in if g == gen { body() } }
    set { flightID += 1 }
  }

  func runPending() {
    let p = pending
    pending = nil
    p?()
  }

  func mark() { started = Date() }

  func time(_ what: String) {
    let s = String(format: "%.2f s", Date().timeIntervalSince(started))
    timings.insert("\(motion.rawValue) \(what): \(s)", at: 0)
    timings = Array(timings.prefix(4))
    log("\(motion.rawValue) \(what): \(s) at speed \(speed)")
  }

  var flightAnim: Animation {
    switch motion {
    case .A: .easeInOut(duration: 0.18)
    case .B: .spring(response: 0.38, dampingFraction: 0.88)
    case .C: .spring(response: 0.46, dampingFraction: 0.86)
    case .D: .spring(response: 0.56, dampingFraction: 0.72)
    }
  }

  var leaveAnim: Animation {
    switch motion {
    case .A: .easeIn(duration: 0.15)
    case .B: .spring(response: 0.34, dampingFraction: 0.95)
    case .C: .spring(response: 0.42, dampingFraction: 0.92)
    case .D: .spring(response: 0.5, dampingFraction: 0.85)
    }
  }

  // MARK: Panel

  func showPanel() {
    if panel == nil || panel?.frame != screen.frame {
      panel?.close()
      let p = makePanel(screen.frame)
      p.level = .statusBar
      p.ignoresMouseEvents = true
      let host = NSHostingView(rootView: StageView(stage: self))
      host.sizingOptions = []
      p.contentView = host
      panel = p
    }
    panel?.orderFrontRegardless()
  }

  // MARK: 1. Capture to Preview

  func captured(_ new: Shot) {
    if phase != .idle, shot != nil { fileInstantly() }
    lastShot = new
    gen += 1
    screen = new.screen
    set {
      shot = new
      toolsOn = false; commentOn = false; rowOn = false
      hovering = false; remaining = Self.timeout
      destination = current
    }
    showPanel()
    panel?.ignoresMouseEvents = true
    phase = .toPreview
    mark()
    let a = local(new.origin), b = thumbRect
    switch motion {
    case .A:
      set { from = b; to = b; t = 1; r0 = 10; r1 = 10; fade = false; shotAlpha = 0
            glassRect = cardRect; glassRadius = 15; glassAlpha = 0 }
      afterCommit { [self] in animate(.easeOut(duration: 0.18), { shotAlpha = 1; glassAlpha = 1 }, done: enterPreview) }
    case .B:
      set { glassRect = cardRect; glassRadius = 15; glassAlpha = 0 }
      fly(a, b, r0: 0, r1: 10, flightAnim) { [self] in
        animate(.easeOut(duration: 0.15), { glassAlpha = 1 })
        enterPreview()
      }
    case .C:
      // The card forms around the Shot where it was, then the two travel as one.
      set { glassRect = a.insetBy(dx: -5, dy: -5); glassRadius = 6; glassAlpha = 0
            from = a; to = a; t = 1; r0 = 0; r1 = 0; fade = false; shotAlpha = 1 }
      afterCommit { [self] in
        animate(.easeOut(duration: 0.12), { glassAlpha = 1 }) { [self] in
          fly(a, b, r0: 0, r1: 10, flightAnim, alongside: { [self] in glassRect = cardRect; glassRadius = 15 }, done: enterPreview)
        }
      }
    case .D:
      set { glassRect = cardRect; glassRadius = 15; glassAlpha = 0 }
      fly(a, b, r0: 0, r1: 10, arc: 0.3, lift: 1, flightAnim) { [self] in
        animate(.easeOut(duration: 0.18), { glassAlpha = 1 })
        enterPreview()
      }
    }
  }

  func enterPreview() {
    phase = .preview
    time("capture → Preview")
    startTimer()
  }

  /// Hover and the countdown. The panel lets clicks through except over the card and its Slot chips.
  func startTimer() {
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
  }

  func stopTimer() { timer?.invalidate(); timer = nil }

  private func tick() {
    guard phase == .preview, let panel else { return }
    let m = NSEvent.mouseLocation, f = screen.frame
    let p = CGPoint(x: m.x - f.minX, y: f.maxY - m.y)
    let hot = cardRect.contains(p) || (hovering && chipsRect.contains(p))
    if hot != hovering {
      withAnimation(.snappy(duration: 0.2)) { hovering = hot }
      if hot { panel.makeKey() }
    }
    panel.ignoresMouseEvents = !hot
    if !hot {
      remaining -= 1.0 / 60
      if remaining <= 0 { leave(.file(current), how: "Auto-filed after 5 s") }
    }
  }

  // MARK: 2. Preview to editor

  func openEditor() {
    guard phase == .preview else { return }
    stopTimer()
    phase = .toEditor
    mark()
    NSApp.activate()
    panel?.ignoresMouseEvents = false
    panel?.makeKey()
    set { hovering = false }
    let a = thumbRect, b = editorShotRect
    switch motion {
    case .A:
      animate(.easeIn(duration: 0.12), { shotAlpha = 0; glassAlpha = 0 }) { [self] in
        set { from = b; to = b; t = 1; r0 = 10; r1 = 10; glassRect = sheetFrame; glassRadius = 24 }
        animate(.easeOut(duration: 0.18), { shotAlpha = 1; glassAlpha = 1; toolsOn = true; commentOn = true; rowOn = true },
                done: enterEditor)
      }
    case .B:
      animate(.easeOut(duration: 0.1), { glassAlpha = 0 })
      fly(a, b, r0: 10, r1: 10, flightAnim) { [self] in
        set { glassRect = sheetFrame; glassRadius = 24 }
        animate(.easeOut(duration: 0.2), { glassAlpha = 1; toolsOn = true; commentOn = true; rowOn = true }, done: enterEditor)
      }
    case .C:
      fly(a, b, r0: 10, r1: 10, flightAnim, alongside: { [self] in glassRect = sheetFrame; glassRadius = 24 }, done: enterEditor)
      animate(.easeOut(duration: 0.22), delay: 0.2, { toolsOn = true; commentOn = true; rowOn = true })
    case .D:
      animate(.easeOut(duration: 0.1), { glassAlpha = 0 })
      fly(a, b, r0: 10, r1: 10, arc: -0.2, lift: 1, flightAnim) { [self] in
        set { glassRect = sheetFrame; glassRadius = 24 }
        let e = Animation.easeOut(duration: 0.22)
        animate(e, { glassAlpha = 1 })
        animate(e, delay: 0.06, { toolsOn = true })
        animate(e, delay: 0.12, { commentOn = true })
        animate(e, delay: 0.18, { rowOn = true }, done: enterEditor)
      }
    }
  }

  func enterEditor() {
    phase = .editor
    time("Preview → editor")
  }

  /// The sheet grows with the Comment; the glass follows it once the editor is open.
  func sheetMeasured(_ r: CGRect) {
    sheetFrame = r
    if phase == .editor { glassRect = r }
  }

  // MARK: 3. Out: filed into a Slot, or discarded

  func leave(_ kind: Leave, how: String) {
    guard phase == .preview || phase == .editor else { return }
    stopTimer()
    let was = phase
    phase = .leaving
    mark()
    panel?.ignoresMouseEvents = true
    let a = to
    animate(.easeIn(duration: 0.1), { toolsOn = false; commentOn = false; rowOn = false; hovering = false })
    let finish = { [self] in self.finish(kind, how: how, from: was) }
    switch (motion, kind) {
    case (.A, _):
      animate(leaveAnim, { shotAlpha = 0; glassAlpha = 0 }, done: finish)
    case (.C, .file):
      let icon = iconRect
      fly(a, icon, r0: r1, r1: 5, fade: true, leaveAnim,
          alongside: { [self] in glassRect = icon.insetBy(dx: -3, dy: -3); glassRadius = 7; glassAlpha = 0 }, done: finish)
    case (_, .file):
      animate(.easeOut(duration: 0.1), { glassAlpha = 0 })
      fly(a, iconRect, r0: r1, r1: 5, arc: motion == .D ? 0.25 : 0, lift: motion == .D ? 1 : 0, fade: true, leaveAnim, done: finish)
    case (_, .discard):
      let c = CGPoint(x: a.midX, y: a.midY + 40)
      let b = CGRect(x: c.x - a.width * 0.4, y: c.y - a.height * 0.4, width: a.width * 0.8, height: a.height * 0.8)
      animate(.easeIn(duration: 0.18), { glassAlpha = 0; if motion == .C { glassRect = b.insetBy(dx: -5, dy: -5) } })
      fly(a, b, r0: r1, r1: r1, fade: true, .easeIn(duration: 0.22), done: finish)
    }
  }

  private func finish(_ kind: Leave, how: String, from was: Phase) {
    if case .file(let i) = kind {
      slots[i] += 1
      current = i
      AppDelegate.shared?.bumpIcon()
      note("\(how) → \(i + 1) \(names[i])")
    } else {
      note(how)
    }
    time(was == .editor ? "editor → out" : "Preview → out")
    reset()
    panel?.orderOut(nil)
    onFiled?()
  }

  /// A new capture while the last Shot is still out files the last one at once.
  private func fileInstantly() {
    stopTimer()
    // A Shot already on its way out is not filed twice; the prototype simply drops it.
    if phase != .leaving {
      slots[current] += 1
      note("Filed by the next capture → \(current + 1)")
    }
    reset()
  }

  /// Clears the Shot but leaves the panel up: ordering it out and straight back in would hide the next Shot's start.
  private func reset() {
    phase = .idle
    set { shot = nil; glassAlpha = 0; shotAlpha = 1; t = 1 }
  }

  // MARK: Actions

  func copy() {
    guard let shot else { return }
    let item = NSPasteboardItem()
    if let png = NSBitmapImageRep(cgImage: shot.cgImage).representation(using: .png, properties: [:]) { item.setData(png, forType: .png) }
    if !shot.comment.isEmpty { item.setString(shot.comment, forType: .string) }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.writeObjects([item])
    note("Copied")
  }

  func note(_ s: String) { lastAction = s; log(s) }
}
