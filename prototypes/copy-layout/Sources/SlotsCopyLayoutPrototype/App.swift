// PROTOTYPE: throwaway. One window: a Slot of Shots on the left, the five copy actions and the
// Copy Slot layout switch in the middle, and what landed on the clipboard on the right.
import SwiftUI
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
  var window: NSWindow!

  func applicationDidFinishLaunching(_ note: Notification) {
    let model = Model()
    window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1500, height: 920),
                      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                      backing: .buffered, defer: false)
    window.title = "PROTOTYPE — Slots copy layout"
    window.contentView = NSHostingView(rootView: RootView(model: model))
    window.center()
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
}

enum SlotLayout: String, CaseIterable, Identifiable {
  case combined = "Combined image", perFile = "One file per Shot", auto = "Auto"
  var id: String { rawValue }
}

@MainActor @Observable
final class Model {
  var slotName = "Login bug"
  var shots: [Shot] = Samples.shots()
  var selection: Shot.ID?
  var layout: SlotLayout = .combined
  var tuning = Tuning()
  var shrinkTarget = 1568
  var autoThreshold = 0.75

  var lastAction = "Nothing copied yet."
  var outputs: [Output] = []
  var lastDir: URL?
  var clipboard = Clipboard.describe()
  var showShrunk = false

  init() { selection = shots.first?.id }

  var index: Int? { shots.firstIndex { $0.id == selection } }
  var selected: Shot? { index.map { shots[$0] } }
  var slug: String { Clipboard.slug(slotName) }

  // MARK: Copy actions (issue #6)

  func copy() {
    guard let i = index else { return }
    emit("Copy (Shot \(i + 1))", [Output(image: Render.banded(shots[i], label: nil, tuning), fileName: "\(slug)-\(i + 1).png")])
  }

  func copyImage() {
    guard let i = index else { return }
    emit("Copy Image (Shot \(i + 1))", [Output(image: shots[i].image, fileName: "\(slug)-\(i + 1).png")])
  }

  func copyComment() {
    guard let s = selected, s.hasComment else { return }
    text("Copy Comment", s.comment)
  }

  func copySlot() {
    guard !shots.isEmpty else { return }
    if shots.count == 1 {
      emit("Copy Slot (one Shot, same as Copy)", [Output(image: Render.banded(shots[0], label: nil, tuning), fileName: "\(slug).png")])
      return
    }
    let pick = layout == .auto ? autoStats.pick : layout
    let tag = layout == .auto ? "Auto picked \(pick.rawValue)" : pick.rawValue
    switch pick {
    case .perFile:
      let n = shots.count
      emit("Copy Slot — \(tag)", shots.enumerated().map {
        Output(image: Render.banded($0.element, label: "\($0.offset + 1)/\(n)", tuning), fileName: "\(slug)-\($0.offset + 1).png")
      })
    default:
      let (img, L) = Render.combined(shots, tuning)
      emit("Copy Slot — \(tag), \(L.rows) row(s), font \(Int(L.fs)) px", [Output(image: img, fileName: "\(slug).png")])
    }
  }

  func copySlotComments() {
    let t = Render.slotComments(shots)
    guard !t.isEmpty else { return }
    text("Copy Slot Comments", t)
  }

  private func emit(_ action: String, _ outs: [Output]) {
    lastDir = Clipboard.writeImages(outs)
    outputs = outs
    let sizes = outs.map { "\($0.fileName) \($0.image.width)×\($0.image.height)" }.joined(separator: ", ")
    lastAction = "\(action): \(sizes)"
    clipboard = Clipboard.describe()
  }

  private func text(_ action: String, _ t: String) {
    Clipboard.writeText(t)
    outputs = []
    lastDir = nil
    lastAction = "\(action): \(t.count) chars of plain text"
    clipboard = Clipboard.describe()
  }

  // MARK: Auto rule

  struct AutoStats {
    var combinedSize = (0, 0)
    var combinedScale = 1.0
    var rows: [(Int, Int, Double, Double)] = []   // (shot, own long edge, own scale, ratio combined/own)
    var worst = 1.0
    var pick: SlotLayout = .combined
  }

  /// Picks the combined image only when every Shot keeps at least `autoThreshold` of the
  /// detail it would have in its own file, after the chat shrinks both to `shrinkTarget`.
  var autoStats: AutoStats {
    var s = AutoStats()
    guard shots.count > 1 else { return s }
    let L = Render.combinedLayout(shots, tuning)
    s.combinedSize = (L.width, L.height)
    s.combinedScale = min(1, Double(shrinkTarget) / Double(max(L.width, L.height)))
    let n = shots.count
    for (i, shot) in shots.enumerated() {
      let size = Render.bandedSize(shot, label: "\(i + 1)/\(n)", tuning)
      let own = min(1, Double(shrinkTarget) / Double(max(size.0, size.1)))
      s.rows.append((i + 1, max(size.0, size.1), own, s.combinedScale / own))
    }
    s.worst = s.rows.map(\.3).min() ?? 1
    s.pick = s.worst >= autoThreshold ? .combined : .perFile
    return s
  }

  // MARK: Shots

  func add(urls: [URL]) {
    for u in urls {
      guard let src = CGImageSourceCreateWithURL(u as CFURL, nil),
            let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }
      let s = Shot(image: img, comment: "", source: u.lastPathComponent)
      shots.append(s)
      selection = s.id
    }
  }

  func capture(fullScreen: Bool) {
    let url = FileManager.default.temporaryDirectory.appending(path: "slots-proto-\(UUID().uuidString).png")
    let p = Process()
    p.executableURL = URL(filePath: "/usr/sbin/screencapture")
    p.arguments = fullScreen ? ["-x", "-m", url.path] : ["-i", "-x", url.path]
    p.terminationHandler = { _ in
      Task { @MainActor in
        self.add(urls: [url])
        NSApp.activate()
      }
    }
    try? p.run()
  }

  func remove() {
    guard let i = index else { return }
    shots.remove(at: i)
    selection = shots.indices.contains(i) ? shots[i].id : shots.last?.id
  }

  func move(_ d: Int) {
    guard let i = index, shots.indices.contains(i + d) else { return }
    shots.swapAt(i, i + d)
  }

  func preset(_ n: Int?) {
    let all = Samples.shots()
    shots = n.map { Array(all.prefix($0)) } ?? all
    selection = shots.first?.id
  }

  func cycleLayout(_ d: Int) {
    let all = SlotLayout.allCases
    layout = all[(all.firstIndex(of: layout)! + d + all.count) % all.count]
  }
}

extension Render {
  /// Size of `banded` without drawing it.
  static func bandedSize(_ shot: Shot, label: String?, _ t: Tuning) -> (Int, Int) {
    let comment = shot.hasComment ? shot.comment : ""
    if label == nil && comment.isEmpty { return (shot.image.width, shot.image.height) }
    let fs = fontSize(longEdge: shot.longEdge, t)
    let w = max(shot.image.width, t.minBandWidth)
    let textH = height(entry(label: label, comment: comment, size: fs), width: CGFloat(w) - 2 * fs)
    return (w, shot.image.height + Int(textH + 2 * fs))
  }
}

// MARK: Views

struct RootView: View {
  @Bindable var model: Model

  var body: some View {
    HStack(spacing: 0) {
      SlotColumn(model: model).frame(width: 300)
      Divider()
      ActionsColumn(model: model).frame(width: 430)
      Divider()
      OutputColumn(model: model).frame(minWidth: 500, maxWidth: .infinity)
    }
    .frame(minWidth: 1300, minHeight: 760)
    .background(
      Group {
        Button("") { model.cycleLayout(-1) }.keyboardShortcut(.leftArrow, modifiers: [.option, .command])
        Button("") { model.cycleLayout(1) }.keyboardShortcut(.rightArrow, modifiers: [.option, .command])
      }.opacity(0)
    )
  }
}

struct SlotColumn: View {
  @Bindable var model: Model

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Slot").font(.caption).foregroundStyle(.secondary)
      TextField("Slot name", text: $model.slotName).textFieldStyle(.roundedBorder)
      Text("Files: \(model.slug)….png").font(.caption.monospaced()).foregroundStyle(.secondary)

      List(selection: $model.selection) {
        ForEach(Array(model.shots.enumerated()), id: \.element.id) { i, s in
          HStack(spacing: 8) {
            Image(decorative: s.image, scale: 1).resizable().aspectRatio(contentMode: .fit)
              .frame(width: 64, height: 44).background(Color.black.opacity(0.05))
            VStack(alignment: .leading, spacing: 2) {
              Text("\(i + 1)/\(model.shots.count)  \(s.image.width)×\(s.image.height)").font(.caption.monospaced().bold())
              Text(s.hasComment ? s.comment : "(no Comment)").font(.caption).lineLimit(2).foregroundStyle(.secondary)
            }
          }
          .tag(s.id)
        }
      }
      .dropDestination(for: URL.self) { urls, _ in model.add(urls: urls); return true }

      HStack {
        Button { model.move(-1) } label: { Image(systemName: "arrow.up") }
        Button { model.move(1) } label: { Image(systemName: "arrow.down") }
        Button { model.remove() } label: { Image(systemName: "minus") }
        Spacer()
        Menu("Presets") {
          Button("Sample Slot (5 Shots)") { model.preset(nil) }
          Button("First 3") { model.preset(3) }
          Button("First 2") { model.preset(2) }
          Button("Only the full-screen Shot") { model.preset(1) }
          Button("Empty") { model.preset(0) }
        }
        .fixedSize()
      }
      .buttonStyle(.glass)
      HStack {
        Button("Add images…") {
          let p = NSOpenPanel()
          p.allowedContentTypes = [.image]
          p.allowsMultipleSelection = true
          if p.runModal() == .OK { model.add(urls: p.urls) }
        }
        Button("Capture region") { model.capture(fullScreen: false) }
        Button("Full screen") { model.capture(fullScreen: true) }
      }
      .buttonStyle(.glass).controlSize(.small)
      Text("Drop image files on the list to add real Shots.").font(.caption2).foregroundStyle(.secondary)
    }
    .padding(14)
  }
}

struct ActionsColumn: View {
  @Bindable var model: Model

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        if let i = model.index {
          Text("Shot \(i + 1)/\(model.shots.count) · \(model.shots[i].source)").font(.headline)
          TextEditor(text: $model.shots[i].comment)
            .font(.system(size: 12, design: .monospaced))
            .frame(height: 140)
            .scrollContentBackground(.hidden)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
        } else {
          Text("No Shot selected").foregroundStyle(.secondary)
        }

        group("Shot") {
          HStack {
            action("Copy", "⌥⌘C", "c", disabled: model.selected == nil, model.copy)
            action("Copy Image", "⌥⌘I", "i", disabled: model.selected == nil, model.copyImage)
            action("Copy Comment", "⌥⌘T", "t", disabled: !(model.selected?.hasComment ?? false), model.copyComment)
          }
        }

        group("Slot") {
          HStack {
            action("Copy Slot", "⌥⌘S", "s", disabled: model.shots.isEmpty, model.copySlot)
            action("Copy Slot Comments", "⌥⌘K", "k", disabled: !model.shots.contains { $0.hasComment }, model.copySlotComments)
          }
          Picker("Copy Slot layout", selection: $model.layout) {
            ForEach(SlotLayout.allCases) { Text($0.rawValue).tag($0) }
          }
          .pickerStyle(.segmented).labelsHidden()
          Text("⌥⌘← / ⌥⌘→ switch layout").font(.caption2).foregroundStyle(.secondary)
        }

        group("Auto rule") {
          HStack {
            Text("Chat shrinks to")
            Picker("", selection: $model.shrinkTarget) {
              ForEach([1000, 1568, 2000, 2048], id: \.self) { Text("\($0) px").tag($0) }
            }.labelsHidden().fixedSize()
          }
          HStack {
            Text("Combined if every Shot keeps ≥ \(Int(model.autoThreshold * 100)) %")
            Slider(value: $model.autoThreshold, in: 0.3...1, step: 0.05)
          }
          AutoTable(model: model)
        }

        group("Band tuning") {
          Stepper("Min font \(Int(model.tuning.minFont)) px", value: $model.tuning.minFont, in: 16...64, step: 2)
          Stepper("Font = long edge / \(Int(model.tuning.fontDivisor))", value: $model.tuning.fontDivisor, in: 24...96, step: 4)
          Stepper("Min band width \(model.tuning.minBandWidth) px", value: $model.tuning.minBandWidth, in: 400...1600, step: 100)
          Stepper(String(format: "Combined aspect %.2f", model.tuning.targetAspect), value: $model.tuning.targetAspect, in: 1...2.4, step: 0.1)
        }
      }
      .padding(14)
    }
  }

  func group<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      c()
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
  }

  func action(_ title: String, _ hint: String, _ key: Character, disabled: Bool, _ run: @escaping () -> Void) -> some View {
    Button(action: run) {
      VStack(spacing: 1) { Text(title); Text(hint).font(.caption2).foregroundStyle(.secondary) }
    }
    .buttonStyle(.glass)
    .keyboardShortcut(KeyEquivalent(key), modifiers: [.option, .command])
    .disabled(disabled)
  }
}

struct AutoTable: View {
  var model: Model

  var body: some View {
    let s = model.autoStats
    VStack(alignment: .leading, spacing: 3) {
      if model.shots.count < 2 {
        Text("One Shot: Copy Slot = Copy.").font(.caption)
      } else {
        Text("Combined \(s.combinedSize.0)×\(s.combinedSize.1) → kept \(pct(s.combinedScale))")
        ForEach(s.rows, id: \.0) { r in
          Text("  \(r.0)/\(model.shots.count) own file long edge \(r.1) → kept \(pct(r.2)), combined/own \(pct(r.3))")
            .foregroundStyle(r.3 < model.autoThreshold ? .red : .primary)
        }
        Text("Auto picks: \(s.pick.rawValue)").bold()
      }
    }
    .font(.caption.monospaced())
  }

  func pct(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }
}

struct OutputColumn: View {
  @Bindable var model: Model

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(model.lastAction).font(.callout.bold()).textSelection(.enabled)
      HStack {
        Toggle("Show as the chat sees it (shrunk to \(model.shrinkTarget) px)", isOn: $model.showShrunk)
        Spacer()
        Button("Open files in Preview") {
          if let d = model.lastDir {
            let files = model.outputs.map { d.appending(path: $0.fileName) }
            NSWorkspace.shared.open(files, withApplicationAt: URL(filePath: "/System/Applications/Preview.app"), configuration: NSWorkspace.OpenConfiguration())
          }
        }
        .disabled(model.lastDir == nil)
        Button("Reveal") { if let d = model.lastDir { NSWorkspace.shared.activateFileViewerSelecting([d]) } }
          .disabled(model.lastDir == nil)
      }
      .buttonStyle(.glass).controlSize(.small)

      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          ForEach(model.outputs) { o in
            let img = model.showShrunk ? Render.shrink(o.image, longEdge: model.shrinkTarget) : o.image
            VStack(alignment: .leading, spacing: 4) {
              Text("\(o.fileName) — \(img.width)×\(img.height) px").font(.caption.monospaced())
              Image(decorative: img, scale: 2).resizable().aspectRatio(contentMode: .fit)
                .frame(maxWidth: CGFloat(img.width) / 2)
                .border(Color.black.opacity(0.15))
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }

      Text("Clipboard now").font(.caption).foregroundStyle(.secondary)
      ScrollView {
        Text(model.clipboard).font(.caption.monospaced()).textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(height: 170)
      .padding(8)
      .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.04)))
    }
    .padding(14)
  }
}
