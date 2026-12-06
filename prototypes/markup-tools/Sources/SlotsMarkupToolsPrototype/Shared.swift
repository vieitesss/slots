// PROTOTYPE: throwaway. Editor pieces copied from the editor-layout prototype: sizing, crop, Comment, buttons, Slot pickers.
import AppKit
import SwiftUI

/// Sizing rule: the Shot is as large as it can be; small Shots enlarge up to 3×,
/// centred horizontally, near the top. The Comment and controls take the Shot's width, never less than `minPane`.
struct Layout {
  static let column: CGFloat = 46
  static let gap: CGFloat = 14
  static let top: CGFloat = 24
  static let margin: CGFloat = 24
  static let minPane: CGFloat = 380

  let shot: CGSize
  let pane: CGFloat
  let scale: CGFloat

  /// `side`: room each side of the Shot needs for columns, padding, and margin. `above`/`below`: room for controls and Comment.
  init(content: CGSize, area: CGSize, side: CGFloat, above: CGFloat = 0, below: CGFloat) {
    let maxW = area.width - 2 * side
    let maxH = area.height - Self.top - above - below
    let fit = min(maxW / content.width, maxH / content.height)
    let grow = max(1, min(Self.minPane / content.width, 240 / content.height, 3))
    scale = min(fit, grow)
    shot = CGSize(width: (content.width * scale).rounded(), height: (content.height * scale).rounded())
    pane = max(shot.width, Self.minPane)
  }
}

/// The crop box over the whole image. Not clipped to the image, so handles at its edge stay whole and reachable.
/// Corners and whole edges resize; inside moves; with `redraws`, dragging outside the box draws a new one.
struct CropOverlay: View {
  @Bindable var store: Store
  /// Where the whole image sits in the overlay, in display points.
  let image: CGRect
  /// The overlay's size: the image plus any room around it.
  let area: CGSize
  enum Handle: CaseIterable { case tl, t, tr, r, br, b, bl, l }
  /// Hit sizes: corners are 30 pt squares, edges are 16 pt bands.
  static let corner: CGFloat = 30, edge: CGFloat = 16
  static let minSide: CGFloat = 20

  var body: some View {
    let k = image.width / store.shot.pointSize.width
    let c = store.cropDraft
    let r = CGRect(x: image.minX + c.minX * k, y: image.minY + c.minY * k, width: c.width * k, height: c.height * k)
    ZStack(alignment: .topLeading) {
      if store.cropStyle.redraws {
        Color.clear.contentShape(Rectangle())
          .frame(width: area.width, height: area.height)
          .gesture(redraw(k: k))
          .pointerStyle(.rectSelection)
      }
      Path { p in p.addRect(image); p.addRect(r) }
        .fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
        .allowsHitTesting(false)
      Color.clear.contentShape(Rectangle())
        .frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
        .gesture(drag(nil, k: k))
        .pointerStyle(.grabIdle)
      Frame(r: r).allowsHitTesting(false)
      ForEach(Handle.allCases, id: \.self) { h in
        let z = zone(h, r)
        Color.clear.contentShape(Rectangle())
          .frame(width: z.width, height: z.height).offset(x: z.minX, y: z.minY)
          .gesture(drag(h, k: k))
          .pointerStyle(.frameResize(position: h.position))
      }
    }
    .frame(width: area.width, height: area.height, alignment: .topLeading)
  }

  /// The box with corner brackets and thirds, like a camera crop.
  struct Frame: View {
    let r: CGRect
    var body: some View {
      Canvas { ctx, _ in
        ctx.stroke(Path(r), with: .color(.white), lineWidth: 1)
        var thirds = Path()
        for i in 1...2 {
          let x = r.minX + r.width * CGFloat(i) / 3, y = r.minY + r.height * CGFloat(i) / 3
          thirds.move(to: CGPoint(x: x, y: r.minY)); thirds.addLine(to: CGPoint(x: x, y: r.maxY))
          thirds.move(to: CGPoint(x: r.minX, y: y)); thirds.addLine(to: CGPoint(x: r.maxX, y: y))
        }
        ctx.stroke(thirds, with: .color(.white.opacity(0.35)), lineWidth: 0.5)
        let L = min(18, r.width / 3, r.height / 3), o: CGFloat = 1.5
        let corners: [(CGFloat, CGFloat, CGFloat, CGFloat)] =
          [(r.minX, r.minY, 1, 1), (r.maxX, r.minY, -1, 1), (r.maxX, r.maxY, -1, -1), (r.minX, r.maxY, 1, -1)]
        var b = Path()
        for (x, y, sx, sy) in corners {
          let cx = x - sx * o, cy = y - sy * o
          b.move(to: CGPoint(x: cx + sx * L, y: cy))
          b.addLine(to: CGPoint(x: cx, y: cy))
          b.addLine(to: CGPoint(x: cx, y: cy + sy * L))
        }
        var shadow = ctx
        shadow.addFilter(.shadow(color: .black.opacity(0.5), radius: 2))
        shadow.stroke(b, with: .color(.white), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
      }
    }
  }

  func zone(_ h: Handle, _ r: CGRect) -> CGRect {
    let c = Self.corner, e = Self.edge
    switch h {
    case .tl: return CGRect(x: r.minX - c / 2, y: r.minY - c / 2, width: c, height: c)
    case .tr: return CGRect(x: r.maxX - c / 2, y: r.minY - c / 2, width: c, height: c)
    case .br: return CGRect(x: r.maxX - c / 2, y: r.maxY - c / 2, width: c, height: c)
    case .bl: return CGRect(x: r.minX - c / 2, y: r.maxY - c / 2, width: c, height: c)
    case .t: return CGRect(x: r.minX + c / 2, y: r.minY - e / 2, width: max(0, r.width - c), height: e)
    case .b: return CGRect(x: r.minX + c / 2, y: r.maxY - e / 2, width: max(0, r.width - c), height: e)
    case .l: return CGRect(x: r.minX - e / 2, y: r.minY + c / 2, width: e, height: max(0, r.height - c))
    case .r: return CGRect(x: r.maxX - e / 2, y: r.minY + c / 2, width: e, height: max(0, r.height - c))
    }
  }

  /// nil moves the whole box.
  func drag(_ h: Handle?, k: CGFloat) -> some Gesture {
    let size = store.shot.pointSize, m = Self.minSide
    return DragGesture(minimumDistance: 0)
      .onChanged { g in
        if store.cropDragStart == nil { store.cropDragStart = store.cropDraft }
        guard let s = store.cropDragStart else { return }
        let dx = g.translation.width / k, dy = g.translation.height / k
        guard let h else {
          let ox = min(max(dx, -s.minX), size.width - s.maxX)
          let oy = min(max(dy, -s.minY), size.height - s.maxY)
          store.cropDraft = s.offsetBy(dx: ox, dy: oy)
          return
        }
        var minX = s.minX, minY = s.minY, maxX = s.maxX, maxY = s.maxY
        if [.tl, .l, .bl].contains(h) { minX = min(max(0, s.minX + dx), maxX - m) }
        if [.tr, .r, .br].contains(h) { maxX = max(min(size.width, s.maxX + dx), minX + m) }
        if [.tl, .t, .tr].contains(h) { minY = min(max(0, s.minY + dy), maxY - m) }
        if [.bl, .b, .br].contains(h) { maxY = max(min(size.height, s.maxY + dy), minY + m) }
        store.cropDraft = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
      }
      .onEnded { _ in store.cropDragStart = nil }
  }

  /// Draws a new box from where the drag starts, clamped to the image. Starting in the room around the image works too.
  func redraw(k: CGFloat) -> some Gesture {
    let size = store.shot.pointSize, m = Self.minSide, image = image
    func p(_ d: CGPoint) -> CGPoint {
      CGPoint(x: min(max(0, (d.x - image.minX) / k), size.width), y: min(max(0, (d.y - image.minY) / k), size.height))
    }
    return DragGesture(minimumDistance: 3)
      .onChanged { g in
        let a = p(g.startLocation), b = p(g.location)
        let w = max(abs(b.x - a.x), m), h = max(abs(b.y - a.y), m)
        store.cropDraft = CGRect(x: min(min(a.x, b.x), size.width - w), y: min(min(a.y, b.y), size.height - h), width: w, height: h)
      }
  }
}

extension CropOverlay.Handle {
  var position: FrameResizePosition {
    switch self {
    case .tl: .topLeading
    case .t: .top
    case .tr: .topTrailing
    case .r: .trailing
    case .br: .bottomTrailing
    case .b: .bottom
    case .bl: .bottomLeading
    case .l: .leading
    }
  }
}

/// Multiline Comment: Return adds a line. Grows from 2 to 6 lines with its text, then scrolls.
/// The height is computed from the text and the width, not measured after layout, so it never goes stale.
struct CommentField: View {
  @Bindable var shot: Shot
  /// Width the field is laid out at.
  let width: CGFloat
  static let size: CGFloat = 14
  static let line = NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: size))

  var body: some View {
    let font = Font.system(size: Self.size)
    TextEditor(text: $shot.comment)
      .font(font)
      .scrollContentBackground(.hidden)
      .frame(width: width, height: Self.height(shot.comment, width: width))
      .overlay(alignment: .topLeading) {
        if shot.comment.isEmpty {
          Text("Add a comment").font(font).foregroundStyle(.tertiary).padding(.leading, 5).allowsHitTesting(false)
        }
      }
  }

  static func height(_ text: String, width: CGFloat) -> CGFloat {
    // A trailing newline starts a line the text system only counts once something is on it.
    let t = text.isEmpty || text.hasSuffix("\n") ? text + " " : text
    // 5 pt line fragment padding each side, plus slack so a rounding difference never hides a line.
    let r = (t as NSString).boundingRect(with: CGSize(width: width - 14, height: .greatestFiniteMagnitude),
                                         options: [.usesLineFragmentOrigin, .usesFontLeading],
                                         attributes: [.font: NSFont.systemFont(ofSize: size)])
    return min(max(ceil(r.height), line * 2), line * 6) + 4
  }
}

struct IconButton: View {
  let symbol: String
  let help: String
  var prominent = false
  var role: ButtonRole?
  let action: () -> Void

  var body: some View {
    let b = Button(role: role, action: action) { Image(systemName: symbol).frame(width: 18, height: 18) }.help(help)
    if prominent { b.buttonStyle(.glassProminent) } else { b.buttonStyle(.glass) }
  }
}

struct DoneButton: View {
  @Bindable var store: Store
  var body: some View {
    Button { store.done() } label: { Text("Done").padding(.horizontal, 6) }
      .buttonStyle(.glassProminent)
      .help(store.saved ? "Done (⌘↩)" : "Save to \(store.names[store.destination]) (⌘↩)")
  }
}

struct CropBar: View {
  @Bindable var store: Store
  var body: some View {
    HStack(spacing: 8) {
      Button("Reset") { store.resetCrop() }.buttonStyle(.glass)
      Button("Cancel") { store.cancelCrop() }.buttonStyle(.glass)
      Button("Apply") { store.applyCrop() }.buttonStyle(.glassProminent).keyboardShortcut(.return, modifiers: [])
    }
  }
}

/// How much a control row says when space runs out: full labels, short labels, then icons only.
enum Fit { case full, short, tight }

struct UndoRecaptureChip: View {
  @Bindable var store: Store
  var fit = Fit.full
  var body: some View {
    if store.showUndoRecapture {
      switch fit {
      case .full:
        HStack(spacing: 8) {
          Text("Re-captured").font(.callout).foregroundStyle(.secondary)
          Button("Undo") { store.undo() }.buttonStyle(.glass)
        }
      case .short:
        Button("Undo") { store.undo() }.buttonStyle(.glass).help("Undo Re-capture (⌘Z)")
      case .tight:
        IconButton(symbol: "arrow.uturn.backward", help: "Undo Re-capture (⌘Z)") { store.undo() }
      }
    }
  }
}

/// Destination picker for a new Shot: the five Slots as text chips, like the palette's Slot row.
struct SlotChips: View {
  @Bindable var store: Store
  var names = true

  var body: some View {
    HStack(spacing: 2) {
      ForEach(0..<5, id: \.self) { i in
        let on = store.destination == i
        HStack(spacing: 5) {
          Text("\(i + 1)").font(.caption.weight(.bold).monospacedDigit())
            .foregroundStyle(names ? .tertiary : .primary)
          if names {
            Text(store.names[i]).font(.callout.weight(on ? .semibold : .regular)).lineLimit(1).fixedSize()
          }
          if store.current == i { Circle().fill(.tint).frame(width: 5, height: 5).help("Current Slot") }
        }
        .foregroundStyle(on ? .primary : .secondary)
        .padding(.horizontal, names ? 10 : 8).padding(.vertical, 5)
        .background { if on { Capsule().fill(.quaternary) } }
        .contentShape(Capsule())
        .onTapGesture { store.destination = i }
        .help("\(store.names[i]) (⌘\(i + 1))")
      }
    }
    .animation(.snappy, value: store.destination)
  }
}

/// Saved Shots already live in a Slot; the editor only says which.
struct SlotLabel: View {
  @Bindable var store: Store
  var fit = Fit.full
  var body: some View {
    let name = store.names[store.savedSlot]
    Label {
      if fit != .tight { Text(fit == .full ? "\(name) · autosaves" : name).lineLimit(1) }
    } icon: {
      Image(systemName: "tray.full")
    }
    .font(.callout).foregroundStyle(.secondary)
    .help("In \(name). Changes save as you make them.")
  }
}

/// Hidden key equivalents. Plain keys (tools, Delete, arrows, ⌘Z) go through the key monitor in App.swift.
struct KeyShortcuts: View {
  @Bindable var store: Store
  var body: some View {
    ZStack {
      Button("") { store.done() }.keyboardShortcut(.return, modifiers: .command)
      Button("") { store.discard() }.keyboardShortcut(.delete, modifiers: .command)
      ForEach(0..<5, id: \.self) { i in
        Button("") { store.destination = i }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
      }
      Button("") { Switcher.step(variant: -1) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option])
      Button("") { Switcher.step(variant: 1) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option])
      Button("") { Switcher.step(size: -1) }.keyboardShortcut(.upArrow, modifiers: [.command, .option])
      Button("") { Switcher.step(size: 1) }.keyboardShortcut(.downArrow, modifiers: [.command, .option])
    }
    .opacity(0)
    .allowsHitTesting(false)
  }
}
