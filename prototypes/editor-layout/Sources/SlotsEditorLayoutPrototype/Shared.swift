// PROTOTYPE: throwaway. Pieces every editor variant uses: sizing, the Shot, crop, placeholder Markup tools, Comment, buttons.
import AppKit
import SwiftUI

/// Sizing rule: the Shot is as large as it can be without enlarging (unless the small-Shot rule says so),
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
  init(content: CGSize, area: CGSize, side: CGFloat, above: CGFloat = 0, below: CGFloat, rule: SmallRule) {
    let maxW = area.width - 2 * side
    let maxH = area.height - Self.top - above - below
    let fit = min(maxW / content.width, maxH / content.height)
    let grow = rule == .enlarge ? max(1, min(Self.minPane / content.width, 240 / content.height, 3)) : 1
    scale = min(fit, grow)
    shot = CGSize(width: (content.width * scale).rounded(), height: (content.height * scale).rounded())
    pane = max(shot.width, Self.minPane)
  }
}

struct ShotView: View {
  @Bindable var store: Store
  let size: CGSize
  var radius: CGFloat = 10

  var body: some View {
    ZStack {
      if store.cropping {
        Image(nsImage: store.shot.fullImage).resizable().interpolation(.high)
        CropOverlay(store: store, size: size)
      } else {
        Image(nsImage: store.shot.visibleImage).resizable().interpolation(.high)
      }
    }
    .frame(width: size.width, height: size.height)
    .clipShape(RoundedRectangle(cornerRadius: radius))
  }
}

struct CropOverlay: View {
  @Bindable var store: Store
  let size: CGSize
  enum Handle { case move, tl, tr, bl, br }

  var body: some View {
    let k = size.width / store.shot.pointSize.width
    let c = store.cropDraft
    let r = CGRect(x: c.minX * k, y: c.minY * k, width: c.width * k, height: c.height * k)
    ZStack(alignment: .topLeading) {
      Path { p in p.addRect(CGRect(origin: .zero, size: size)); p.addRect(r) }
        .fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
      Rectangle().fill(.white.opacity(0.001))
        .overlay(Rectangle().stroke(.white, lineWidth: 1.5))
        .frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
        .gesture(drag(.move, k: k))
      ForEach([Handle.tl, .tr, .bl, .br], id: \.self) { h in
        Circle().fill(.white).shadow(radius: 2).frame(width: 14, height: 14)
          .offset(x: (h == .tl || h == .bl ? r.minX : r.maxX) - 7, y: (h == .tl || h == .tr ? r.minY : r.maxY) - 7)
          .gesture(drag(h, k: k))
      }
    }
    .frame(width: size.width, height: size.height, alignment: .topLeading)
  }

  func drag(_ h: Handle, k: CGFloat) -> some Gesture {
    let size = store.shot.pointSize
    return DragGesture(minimumDistance: 0)
      .onChanged { g in
        if store.cropDragStart == nil { store.cropDragStart = store.cropDraft }
        guard let s = store.cropDragStart else { return }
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
        store.cropDraft = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
      }
      .onEnded { _ in store.cropDragStart = nil }
  }
}

/// Placeholder Markup tools: they select but do not draw. Their design is a separate ticket.
struct ToolColumn: View {
  @Bindable var store: Store
  var crop = false
  static let tools = [
    ("cursorarrow", "Select"), ("rectangle", "Rectangle"), ("circle", "Ellipse"), ("line.diagonal", "Line"),
    ("arrow.up.right", "Arrow"), ("textformat", "Text"), ("pencil.tip", "Pen"), ("highlighter", "Highlighter"),
    ("plus.magnifyingglass", "Loupe"),
  ]

  var body: some View {
    VStack(spacing: 2) {
      ForEach(Self.tools.indices, id: \.self) { i in
        let on = store.tool == i
        Button { store.tool = i } label: {
          Image(systemName: Self.tools[i].0).font(.system(size: 14, weight: .medium))
            .frame(width: 34, height: 32)
            .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .background { if on { RoundedRectangle(cornerRadius: 9).fill(.tint.opacity(0.18)) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Self.tools[i].1)
      }
      Circle().fill(.red).overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 2))
        .frame(width: 18, height: 18).padding(.vertical, 7).help("Colour (placeholder)")
      if crop {
        Divider().frame(width: 24).padding(.bottom, 2)
        Button { store.toggleCrop() } label: {
          Image(systemName: "crop").font(.system(size: 14, weight: .medium)).frame(width: 34, height: 32)
            .foregroundStyle(store.cropping ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Crop (keeps the whole image underneath)")
      }
    }
    .padding(.vertical, 6)
    .frame(width: Layout.column)
    .glassEffect(in: RoundedRectangle(cornerRadius: 23))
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
          Button("Undo") { store.undoRecapture() }.buttonStyle(.glass)
        }
      case .short:
        Button("Undo") { store.undoRecapture() }.buttonStyle(.glass).help("Undo Re-capture")
      case .tight:
        IconButton(symbol: "arrow.uturn.backward", help: "Undo Re-capture") { store.undoRecapture() }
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

/// Hidden key equivalents shared by every variant.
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
