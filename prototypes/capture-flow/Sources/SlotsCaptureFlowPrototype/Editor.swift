// PROTOTYPE: throwaway. The editor (Markup, crop, Comment, destination) in three variants.
import AppKit
import PaperKit
import SwiftUI

@MainActor final class MarkupSession: NSObject, PaperMarkupViewController.Delegate {
  let shot: Shot
  let paper: PaperMarkupViewController
  let toolbar: MarkupToolbarViewController
  private var flattenTask: Task<Void, Never>?

  init(shot: Shot) {
    self.shot = shot
    var fs = FeatureSet.latest
    fs.remove(.images)
    fs.remove(.stickers)
    fs.remove(.links)
    fs.shapes = [.rectangle, .ellipse, .line, .arrowShape]
    paper = PaperMarkupViewController(markup: shot.markup, supportedFeatureSet: fs)
    paper.zoomRange = 0.05...8
    let iv = NSImageView(frame: CGRect(origin: .zero, size: shot.pointSize))
    iv.image = NSImage(cgImage: shot.image, size: shot.pointSize)
    iv.imageScaling = .scaleAxesIndependently
    paper.contentView = iv
    toolbar = MarkupToolbarViewController(supportedFeatureSet: fs)
    super.init()
    toolbar.delegate = paper
    paper.delegate = self
  }

  func fit(animated: Bool = false) {
    paper.setContentVisibleFrame(shot.crop ?? CGRect(origin: .zero, size: shot.pointSize), animated: animated)
  }

  func paperMarkupViewControllerDidChangeMarkup(_ p: PaperMarkupViewController) {
    guard let m = p.markup else { return }
    shot.markup = m
    flattenTask?.cancel()
    flattenTask = Task { [shot] in
      try? await Task.sleep(for: .milliseconds(250))
      guard !Task.isCancelled else { return }
      await shot.reflatten()
    }
  }
  func paperMarkupViewControllerDidChangeSelection(_ p: PaperMarkupViewController) {}
  func paperMarkupViewControllerDidBeginDrawing(_ p: PaperMarkupViewController) {}
  func paperMarkupViewControllerDidChangeContentVisibleFrame(_ p: PaperMarkupViewController) {}
}

struct PaperCanvas: NSViewControllerRepresentable {
  let session: MarkupSession
  func makeNSViewController(context: Context) -> PaperMarkupViewController { session.paper }
  func updateNSViewController(_ vc: PaperMarkupViewController, context: Context) {}
}

struct PaperToolbar: NSViewControllerRepresentable {
  let session: MarkupSession
  func makeNSViewController(context: Context) -> MarkupToolbarViewController { session.toolbar }
  func updateNSViewController(_ vc: MarkupToolbarViewController, context: Context) {}
}

@MainActor @Observable final class EditorModel {
  let shot: Shot
  let saved: Bool
  let variant: Variant
  var destination: Int
  var cropping = false
  var cropDraft = CGRect.zero
  var cropBackdrop: NSImage?
  @ObservationIgnored var cropDragStart: CGRect?
  var showUndoRecapture: Bool
  @ObservationIgnored let session: MarkupSession

  init(shot: Shot, saved: Bool, variant: Variant, showUndoRecapture: Bool) {
    self.shot = shot
    self.saved = saved
    self.variant = variant
    self.showUndoRecapture = showUndoRecapture
    destination = Store.shared.slotIndex(of: shot) ?? Store.shared.current
    session = MarkupSession(shot: shot)
  }

  var full: CGRect { CGRect(origin: .zero, size: shot.pointSize) }
  var slotName: String { Store.shared.names[Store.shared.slotIndex(of: shot) ?? destination] }

  func startCrop() {
    cropDraft = shot.crop ?? full
    Task {
      cropBackdrop = NSImage(cgImage: await Render.flatten(shot, uncropped: true), size: .zero)
      cropping = true
    }
  }

  func applyCrop() {
    shot.crop = cropDraft.equalTo(full) ? nil : cropDraft
    cropping = false
    session.fit(animated: true)
    Task { await shot.reflatten() }
  }

  func cancelCrop() { cropping = false }
  func resetCrop() { cropDraft = full }
}

@MainActor final class EditorController: NSObject, NSWindowDelegate {
  static let shared = EditorController()
  var window: NSWindow?
  var model: EditorModel?
  var previousApp: NSRunningApplication?
  private var tearingDown = false

  func open(_ shot: Shot, saved: Bool, showUndoRecapture: Bool = false) {
    if model != nil { done() }
    let m = EditorModel(shot: shot, saved: saved, variant: Store.shared.variant(.editor), showUndoRecapture: showUndoRecapture)
    model = m
    if let front = NSWorkspace.shared.frontmostApplication, front != .current { previousApp = front }
    let screen = NSScreen.screens.first { Grab.displayID($0) == shot.screenID } ?? NSScreen.main!
    let vf = screen.visibleFrame
    let img = shot.pointSize
    let w: NSWindow
    switch m.variant {
    case .A:
      let k = min(1, (vf.width * 0.85 - 280) / img.width, (vf.height * 0.85 - 56) / img.height)
      let size = CGSize(width: max(820, img.width * k + 280), height: max(500, img.height * k + 56))
      w = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                   styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                   backing: .buffered, defer: false)
      w.titlebarAppearsTransparent = true
      w.titleVisibility = .hidden
      w.title = "Edit Shot"
      w.isReleasedWhenClosed = false
      w.contentView = NSHostingView(rootView: EditorA(model: m))
      w.center()
    case .B:
      let k = min(1, (vf.width * 0.8 - 40) / img.width, (vf.height * 0.8 - 150) / img.height)
      let size = CGSize(width: max(680, img.width * k + 40), height: max(440, img.height * k + 150))
      let p = makePanel(CGRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2, width: size.width, height: size.height), nonactivating: false)
      p.hasShadow = true
      p.level = .floating
      p.isMovableByWindowBackground = true
      p.contentView = NSHostingView(rootView: EditorB(model: m))
      w = p
    case .C:
      let p = makePanel(screen.frame, nonactivating: false)
      p.level = .floating
      p.contentView = NSHostingView(rootView: EditorC(model: m, layout: InPlaceLayout(shot: shot, screen: screen)))
      w = p
    }
    w.delegate = self
    window = w
    NSApp.activate()
    w.makeKeyAndOrderFront(nil)
    for delay in [0.05, 0.3] {
      DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak m] in m?.session.fit() }
    }
    Store.shared.note(saved ? "Editing saved Shot in \(m.slotName)" : "Editor opened")
  }

  func done() {
    guard let m = model else { return }
    if m.saved { Store.shared.note("Autosaved · Done") }
    else { Store.shared.file(m.shot, into: m.destination, how: "Editor Done") }
    let shot = m.shot
    Task { await shot.reflatten() }
    teardown()
  }

  func discard() {
    guard let m = model, !m.saved else { return }
    Store.shared.note("Discarded in editor")
    teardown()
  }

  func copy() {
    guard let m = model else { return }
    let shot = m.shot
    Task { await Render.copy(shot); Store.shared.note("Copied from editor") }
  }

  func recapture() {
    guard let m = model, m.saved else { return }
    let shot = m.shot
    teardown(reactivate: false)
    CaptureSession.start { [weak self] new in
      guard let self else { return }
      if let new { shot.recapture(from: new); Store.shared.note("Re-captured") }
      self.open(shot, saved: true, showUndoRecapture: new != nil)
    }
  }

  func undoRecapture() {
    guard let m = model else { return }
    let shot = m.shot
    shot.undoRecapture()
    Store.shared.note("Re-capture undone")
    teardown(reactivate: false)
    open(shot, saved: true)
  }

  private func teardown(reactivate: Bool = true) {
    tearingDown = true
    window?.orderOut(nil)
    window?.close()
    window = nil
    model = nil
    tearingDown = false
    if reactivate { previousApp?.activate() }
  }

  func windowWillClose(_ notification: Notification) { if !tearingDown { done() } }
  func windowDidResize(_ notification: Notification) { model?.session.fit() }
}

// MARK: - Shared pieces

struct CanvasArea: View {
  let model: EditorModel
  var body: some View {
    ZStack {
      PaperCanvas(session: model.session)
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { _ in
          let session = model.session
          DispatchQueue.main.async { session.fit() }
        }
      if model.cropping, let bg = model.cropBackdrop {
        CropOverlay(model: model, image: bg).background(Color(nsColor: .windowBackgroundColor))
      }
    }
    .overlay(alignment: .bottom) {
      if model.showUndoRecapture && model.shot.beforeRecapture != nil {
        HStack(spacing: 10) {
          Text("Re-captured. Markup and crop cleared.").font(.callout)
          Button("Undo") { EditorController.shared.undoRecapture() }
            .keyboardShortcut("z", modifiers: .command)
            .buttonStyle(.glassProminent)
          Button { model.showUndoRecapture = false } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .glassEffect(in: Capsule())
        .padding(16)
      }
    }
  }
}

struct ToolbarOrCropBar: View {
  let model: EditorModel
  var body: some View {
    if model.cropping {
      HStack(spacing: 8) {
        Text("Crop").font(.headline)
        Button("Reset") { model.resetCrop() }.buttonStyle(.glass)
        Button("Cancel") { model.cancelCrop() }.buttonStyle(.glass)
        Button("Apply") { model.applyCrop() }.buttonStyle(.glassProminent).keyboardShortcut(.return, modifiers: [])
      }
    } else {
      PaperToolbar(session: model.session)
    }
  }
}

struct CropToggle: View {
  let model: EditorModel
  var body: some View {
    Button { model.cropping ? model.cancelCrop() : model.startCrop() } label: {
      Image(systemName: "crop").frame(width: 18, height: 18)
    }
    .buttonStyle(model.cropping ? AnyPrimitiveButtonStyle(.glassProminent) : AnyPrimitiveButtonStyle(.glass))
    .help("Crop (keeps the full image underneath)")
  }
}

struct EditorActions: View {
  let model: EditorModel
  var compact = false
  var body: some View {
    HStack(spacing: 8) {
      if model.saved {
        Button { EditorController.shared.recapture() } label: { Label("Re-capture", systemImage: "camera.viewfinder") }
          .buttonStyle(.glass)
      } else {
        Button(role: .destructive) { EditorController.shared.discard() } label: {
          if compact { Image(systemName: "trash") } else { Text("Discard") }
        }
        .buttonStyle(.glass)
        .keyboardShortcut(.delete, modifiers: .command)
        .help("Discard (⌘⌫)")
      }
      Button { EditorController.shared.copy() } label: { Image(systemName: "doc.on.doc") }
        .buttonStyle(.glass).help("Copy image + Comment")
      Button { EditorController.shared.done() } label: { Text("Done").padding(.horizontal, 6) }
        .buttonStyle(.glassProminent)
        .keyboardShortcut(.return, modifiers: .command)
        .help(model.saved ? "Done (⌘↩)" : "Save to \(Store.shared.names[model.destination]) (⌘↩)")
    }
  }
}

/// Destination chips 1–5, defaulting to the Current Slot.
struct DestinationChips: View {
  @Bindable var model: EditorModel
  private var store: Store { .shared }
  var body: some View {
    HStack(spacing: 6) {
      ForEach(0..<5, id: \.self) { i in
        Button { model.destination = i } label: {
          Text("\(i + 1)").font(.system(size: 13, weight: .semibold)).monospacedDigit().frame(width: 18, height: 18)
        }
        .buttonStyle(model.destination == i ? AnyPrimitiveButtonStyle(.glassProminent) : AnyPrimitiveButtonStyle(.glass))
        .buttonBorderShape(.circle)
        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
        .help("\(store.names[i]) (⌘\(i + 1))")
      }
    }
  }
}

struct DestinationList: View {
  @Bindable var model: EditorModel
  private var store: Store { .shared }
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(0..<5, id: \.self) { i in
        Button { model.destination = i } label: {
          HStack {
            Image(systemName: model.destination == i ? "largecircle.fill.circle" : "circle")
              .foregroundStyle(model.destination == i ? Color.accentColor : .secondary)
            Text(store.names[i])
            Spacer()
            Text("\(store.slots[i].count)").foregroundStyle(.secondary).monospacedDigit()
            Text("⌘\(i + 1)").font(.caption).foregroundStyle(.tertiary)
          }
          .contentShape(Rectangle())
          .padding(.vertical, 5)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
      }
    }
  }
}

// MARK: - Crop

struct CropOverlay: View {
  @Bindable var model: EditorModel
  let image: NSImage


  enum Handle: CaseIterable { case move, tl, tr, bl, br }

  var body: some View {
    GeometryReader { geo in
      let size = model.shot.pointSize
      let k = min(geo.size.width / size.width, geo.size.height / size.height) * 0.94
      let disp = CGRect(x: (geo.size.width - size.width * k) / 2, y: (geo.size.height - size.height * k) / 2,
                        width: size.width * k, height: size.height * k)
      let c = model.cropDraft
      let r = CGRect(x: disp.minX + c.minX * k, y: disp.minY + c.minY * k, width: c.width * k, height: c.height * k)
      ZStack(alignment: .topLeading) {
        Image(nsImage: image).resizable().frame(width: disp.width, height: disp.height).offset(x: disp.minX, y: disp.minY)
        Path { p in p.addRect(disp); p.addRect(r) }.fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
        Rectangle().fill(.white.opacity(0.001))
          .overlay(Rectangle().stroke(.white, lineWidth: 1.5))
          .frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
          .gesture(drag(.move, k: k, size: size))
        ForEach([Handle.tl, .tr, .bl, .br], id: \.self) { h in
          Circle().fill(.white).shadow(radius: 2).frame(width: 14, height: 14)
            .offset(x: (h == .tl || h == .bl ? r.minX : r.maxX) - 7, y: (h == .tl || h == .tr ? r.minY : r.maxY) - 7)
            .gesture(drag(h, k: k, size: size))
        }
        Text("\(Int(c.width)) × \(Int(c.height)) pt").font(.caption.monospacedDigit())
          .padding(.horizontal, 8).padding(.vertical, 3).glassEffect(in: Capsule())
          .offset(x: r.minX, y: max(0, r.minY - 26))
      }
    }
  }

  func drag(_ h: Handle, k: CGFloat, size: CGSize) -> some Gesture {
    DragGesture(minimumDistance: 0)
      .onChanged { g in
        if model.cropDragStart == nil { model.cropDragStart = model.cropDraft }
        guard let s = model.cropDragStart else { return }
        let dx = g.translation.width / k, dy = g.translation.height / k
        var minX = s.minX, minY = s.minY, maxX = s.maxX, maxY = s.maxY
        switch h {
        case .move:
          let ox = min(max(dx, -s.minX), size.width - s.maxX)
          let oy = min(max(dy, -s.minY), size.height - s.maxY)
          minX += ox; maxX += ox; minY += oy; maxY += oy
        case .tl: minX = min(max(0, s.minX + dx), maxX - 20); minY = min(max(0, s.minY + dy), maxY - 20)
        case .tr: maxX = max(min(size.width, s.maxX + dx), minX + 20); minY = min(max(0, s.minY + dy), maxY - 20)
        case .bl: minX = min(max(0, s.minX + dx), maxX - 20); maxY = max(min(size.height, s.maxY + dy), minY + 20)
        case .br: maxX = max(min(size.width, s.maxX + dx), minX + 20); maxY = max(min(size.height, s.maxY + dy), minY + 20)
        }
        model.cropDraft = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
      }
      .onEnded { _ in model.cropDragStart = nil }
  }
}

// MARK: - A: document window

struct EditorA: View {
  @Bindable var model: EditorModel
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Color.clear.frame(width: 64, height: 1)
        ToolbarOrCropBar(model: model).frame(height: 44).frame(maxWidth: 560)
        Spacer(minLength: 8)
        CropToggle(model: model)
        EditorActions(model: model)
      }
      .padding(.horizontal, 12)
      .frame(height: 56)
      Divider()
      HStack(spacing: 0) {
        CanvasArea(model: model)
        Divider()
        VStack(alignment: .leading, spacing: 12) {
          Text("Comment").font(.headline)
          TextEditor(text: Bindable(model.shot).comment)
            .font(.body)
            .scrollContentBackground(.hidden)
            .padding(8)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            .frame(minHeight: 140, maxHeight: 260)
          Text("Copied as text alongside the image.").font(.caption).foregroundStyle(.secondary)
          Divider().padding(.vertical, 4)
          if model.saved {
            Label("In \(model.slotName) · autosaves", systemImage: "tray.full").foregroundStyle(.secondary)
          } else {
            Text("Save to").font(.headline)
            DestinationList(model: model)
          }
          Spacer()
          Text("\(Int(model.shot.pointSize.width)) × \(Int(model.shot.pointSize.height)) pt @\(Int(model.shot.scale))x")
            .font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(width: 280)
      }
    }
    .ignoresSafeArea()
  }
}

// MARK: - B: floating glass HUD

struct EditorB: View {
  @Bindable var model: EditorModel
  var body: some View {
    VStack(spacing: 10) {
      HStack(spacing: 10) {
        if !model.saved {
          Button { EditorController.shared.discard() } label: { Image(systemName: "xmark").frame(width: 18, height: 18) }
            .buttonStyle(.glass).buttonBorderShape(.circle).keyboardShortcut(.delete, modifiers: .command).help("Discard (⌘⌫)")
        }
        Spacer(minLength: 0)
        ToolbarOrCropBar(model: model)
          .frame(width: model.cropping ? nil : 460, height: 40)
          .padding(.horizontal, 10).padding(.vertical, 2)
          .glassEffect(in: Capsule())
        Spacer(minLength: 0)
        CropToggle(model: model)
      }
      CanvasArea(model: model)
        .clipShape(RoundedRectangle(cornerRadius: 16))
      HStack(alignment: .bottom, spacing: 10) {
        TextField("Add a comment for the agent…", text: Bindable(model.shot).comment, axis: .vertical)
          .textFieldStyle(.plain)
          .lineLimit(1...4)
          .padding(.vertical, 7)
          .padding(.leading, 6)
        if model.saved {
          Button { EditorController.shared.recapture() } label: { Image(systemName: "camera.viewfinder") }
            .buttonStyle(.glass).help("Re-capture")
        } else {
          DestinationChips(model: model)
        }
        Button { EditorController.shared.copy() } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.glass)
        Button("Done") { EditorController.shared.done() }
          .buttonStyle(.glassProminent).keyboardShortcut(.return, modifiers: .command)
      }
      .padding(8)
      .glassEffect(in: RoundedRectangle(cornerRadius: 22))
    }
    .padding(14)
    .glassEffect(in: RoundedRectangle(cornerRadius: 30))
  }
}

// MARK: - C: in place

struct InPlaceLayout {
  /// Panel-local, top-left origin.
  var shot: CGRect
  var toolbarCenter: CGPoint
  var note: CGPoint
  static let noteWidth: CGFloat = 280

  @MainActor init(shot s: Shot, screen: NSScreen) {
    let sf = screen.frame
    let size = sf.size
    var r = CGRect(x: s.screenFrame.minX - sf.minX, y: sf.maxY - s.screenFrame.maxY, width: s.screenFrame.width, height: s.screenFrame.height)
    let noteW = Self.noteWidth
    if r.width > size.width - noteW - 80 || r.height > size.height - 160 {
      let k = min((size.width - noteW - 120) / r.width, (size.height - 180) / r.height)
      let w = r.width * k, h = r.height * k
      r = CGRect(x: (size.width - noteW - 24 - w) / 2, y: (size.height - h) / 2 + 20, width: w, height: h)
    }
    r.origin.x = min(max(r.minX, 20), size.width - r.width - 20)
    r.origin.y = min(max(r.minY, 20), size.height - r.height - 20)
    shot = r
    let tbY = r.minY >= 74 ? r.minY - 32 : (size.height - r.maxY >= 74 ? r.maxY + 32 : r.minY + 32)
    toolbarCenter = CGPoint(x: min(max(r.midX, 270), size.width - 270), y: tbY)
    var nx = r.maxX + 16
    if nx + noteW > size.width - 16 { nx = r.minX - 16 - noteW }
    if nx < 16 { nx = size.width - noteW - 16 }
    note = CGPoint(x: nx, y: min(max(r.minY, 40), size.height - 380))
  }
}

struct EditorC: View {
  @Bindable var model: EditorModel
  let layout: InPlaceLayout

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.black.opacity(0.38)
        .contentShape(Rectangle())
        .onTapGesture { EditorController.shared.done() }
      CanvasArea(model: model)
        .frame(width: layout.shot.width, height: layout.shot.height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.5), radius: 24, y: 8)
        .offset(x: layout.shot.minX, y: layout.shot.minY)
      HStack(spacing: 8) {
        ToolbarOrCropBar(model: model).frame(width: model.cropping ? nil : 440, height: 40)
        CropToggle(model: model)
      }
      .padding(.horizontal, 10).padding(.vertical, 4)
      .glassEffect(in: Capsule())
      .fixedSize()
      .position(layout.toolbarCenter)
      VStack(alignment: .leading, spacing: 10) {
        Label("Comment", systemImage: "note.text").font(.headline)
        TextEditor(text: Bindable(model.shot).comment)
          .font(.system(size: 14))
          .scrollContentBackground(.hidden)
          .padding(6)
          .frame(height: 150)
          .background(Color.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
        if model.saved {
          Text("In \(model.slotName) · autosaves").font(.caption).foregroundStyle(.secondary)
        } else {
          Text("Save to").font(.caption).foregroundStyle(.secondary)
          DestinationChips(model: model)
        }
        EditorActions(model: model, compact: true)
        Text("Click outside = Done").font(.caption2).foregroundStyle(.tertiary)
      }
      .padding(14)
      .frame(width: InPlaceLayout.noteWidth)
      .glassEffect(.regular.tint(.yellow.opacity(0.15)), in: RoundedRectangle(cornerRadius: 20))
      .offset(x: layout.note.x, y: layout.note.y)
    }
    .ignoresSafeArea()
  }
}
