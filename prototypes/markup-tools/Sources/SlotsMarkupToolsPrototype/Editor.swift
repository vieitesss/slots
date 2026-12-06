// PROTOTYPE: throwaway. The editor from the layout decision (one glass sheet, tool column on its left)
// with Markup drawn over the Shot and the pointer layer that draws, picks, moves, and resizes marks.
import AppKit
import SwiftUI

struct EditorRoot: View {
  @Bindable var store: Store
  let area: CGSize

  var body: some View {
    ZStack(alignment: .top) {
      Editor(store: store, area: area).padding(.top, Layout.top)
    }
    .frame(width: area.width, height: area.height, alignment: .top)
    .background(KeyShortcuts(store: store))
  }
}

struct Editor: View {
  @Bindable var store: Store
  let area: CGSize

  var body: some View {
    let l = Layout(content: store.layoutContent, area: area, side: 98, below: 202)
    VStack(spacing: 12) {
      ShotView(store: store, size: l.shot).frame(width: l.pane)
      CommentField(shot: store.shot, width: l.pane)
      if store.cropping {
        HStack { Spacer(); CropBar(store: store) }
      } else {
        ViewThatFits(in: .horizontal) {
          row(.full)
          row(.short)
          row(.tight)
        }
      }
    }
    .frame(width: l.pane)
    .padding(14)
    .glassEffect(in: RoundedRectangle(cornerRadius: 24))
    .overlay(alignment: .topLeading) {
      ToolColumn(store: store).offset(x: -(Layout.column + Layout.gap))
    }
  }

  func row(_ fit: Fit) -> some View {
    HStack(spacing: 8) {
      if store.saved { SlotLabel(store: store, fit: fit) } else { SlotChips(store: store, names: fit == .full) }
      Spacer(minLength: 8)
      UndoRecaptureChip(store: store, fit: fit)
      if store.saved { IconButton(symbol: "camera.viewfinder", help: "Re-capture") { store.recapture() } }
      IconButton(symbol: "doc.on.doc", help: "Copy image + Comment") { store.copy() }
      if !store.saved { IconButton(symbol: "trash", help: "Discard (⌘⌫)", role: .destructive) { store.discard() } }
      DoneButton(store: store)
    }
    .fixedSize(horizontal: true, vertical: false)
    .frame(minWidth: 0, maxWidth: .infinity)
  }
}

struct ShotView: View {
  @Bindable var store: Store
  let size: CGSize
  var radius: CGFloat = 10

  /// Room around the image while cropping, so the crop handles never sit on the Shot's edge.
  static let cropMargin: CGFloat = 22

  var body: some View {
    let shot = store.shot
    let cropping = store.cropping
    let content = cropping ? shot.pointSize : shot.visibleSize
    let inset: CGFloat = cropping && store.cropStyle.hasMargin ? Self.cropMargin : 0
    let k = min((size.width - 2 * inset) / content.width, (size.height - 2 * inset) / content.height)
    let inner = CGSize(width: content.width * k, height: content.height * k)
    let origin = CGPoint(x: (size.width - inner.width) / 2, y: (size.height - inner.height) / 2)
    let map = Mapper(k: k, o: cropping ? .zero : (shot.crop?.origin ?? .zero))
    var marks = shot.marks
    if let d = store.draft { marks.append(d) }
    return ZStack(alignment: .topLeading) {
      Image(nsImage: cropping ? shot.fullImage : shot.visibleImage).resizable().interpolation(.high)
      MarkupCanvas(marks: marks, map: map, image: shot.fullImage, imageSize: shot.pointSize, hidden: store.editingText)
    }
    .frame(width: inner.width, height: inner.height)
    .clipShape(RoundedRectangle(cornerRadius: inset > 0 ? 4 : radius))
    .offset(x: origin.x, y: origin.y)
    .frame(width: size.width, height: size.height, alignment: .topLeading)
    .overlay(alignment: .topLeading) {
      if cropping {
        CropOverlay(store: store, image: CGRect(origin: origin, size: inner), area: size)
      } else {
        MarkupLayer(store: store, map: map, size: size)
      }
    }
  }
}

/// Everything over the Shot that is not clipped to it: selection, the pointer, the text editor, and C's bar.
struct MarkupLayer: View {
  @Bindable var store: Store
  let map: Mapper
  let size: CGSize

  var body: some View {
    let selected = store.selectedMark
    let hovered = store.hover.flatMap(store.mark)
    let editing = store.editingText.flatMap(store.mark)
    ZStack(alignment: .topLeading) {
      SelectionCanvas(selected: selected, hovered: hovered == selected ? nil : hovered, map: map,
                      handles: editing == nil && !(store.dragging && store.draft != nil))
      Color.clear
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { g in
              if !store.pressed {
                store.pressed = true
                store.down(g.startLocation, map: map)
              }
              store.drag(g.location, map: map)
            }
            .onEnded { g in
              store.pressed = false
              store.up(g.location, map: map)
            }
        )
        .onContinuousHover { phase in
          switch phase {
          case .active(let p): store.hoverAt(p, map: map)
          case .ended: store.hoverAt(nil, map: map)
          }
        }
        .pointerStyle(pointer)
      if let editing { TextEditOverlay(store: store, id: editing.id, map: map) }
      if store.variant == .C, let m = selected, editing == nil, !store.dragging {
        let r = map.d(m.bounds)
        let above = r.minY > 44
        ContextBar(store: store, mark: m)
          .position(x: min(max(r.midX, 80), size.width - 80), y: above ? r.minY - 26 : r.maxY + 26)
      }
    }
    .frame(width: size.width, height: size.height, alignment: .topLeading)
  }

  var pointer: PointerStyle {
    if let h = store.hoverHandle {
      switch h {
      case .tl: return .frameResize(position: .topLeading)
      case .t: return .frameResize(position: .top)
      case .tr: return .frameResize(position: .topTrailing)
      case .r: return .frameResize(position: .trailing)
      case .br: return .frameResize(position: .bottomTrailing)
      case .b: return .frameResize(position: .bottom)
      case .bl: return .frameResize(position: .bottomLeading)
      case .l: return .frameResize(position: .leading)
      case .start, .end: return .grabIdle
      }
    }
    if let id = store.hover {
      if store.tool == .draw(.text), store.mark(id)?.kind == .text { return .horizontalText }
      return store.dragging ? .grabActive : .grabIdle
    }
    switch store.tool {
    case .select: return .default
    case .draw(.text): return .horizontalText
    case .draw: return .rectSelection
    }
  }
}

/// Hover outline, selection outline, and handles.
struct SelectionCanvas: View {
  let selected: Mark?
  let hovered: Mark?
  let map: Mapper
  let handles: Bool

  var body: some View {
    Canvas { ctx, _ in
      let tint = Color.accentColor
      if let h = hovered { outline(h, &ctx, color: tint.opacity(0.7), dash: []) }
      guard let s = selected else { return }
      outline(s, &ctx, color: tint, dash: [4, 3])
      guard handles else { return }
      for (_, p) in s.handles {
        let d = map.d(p)
        let r = CGRect(x: d.x - 4.5, y: d.y - 4.5, width: 9, height: 9)
        var c = ctx
        c.addFilter(.shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5))
        c.fill(Path(ellipseIn: r), with: .color(.white))
        ctx.stroke(Path(ellipseIn: r), with: .color(tint), lineWidth: 1.5)
      }
    }
    .allowsHitTesting(false)
  }

  func outline(_ m: Mark, _ ctx: inout GraphicsContext, color: Color, dash: [CGFloat]) {
    if m.kind == .line || m.kind == .arrow {
      guard dash.isEmpty else { return }
      let p = Path { $0.move(to: map.d(m.a)); $0.addLine(to: map.d(m.b)) }
      ctx.stroke(p, with: .color(color.opacity(0.5)), style: StrokeStyle(lineWidth: m.lineWidth * map.k + 6, lineCap: .round))
      return
    }
    let r = map.d(m.bounds).insetBy(dx: -4, dy: -4)
    ctx.stroke(Path(roundedRect: r, cornerRadius: 3), with: .color(color), style: StrokeStyle(lineWidth: 1, dash: dash))
  }
}

/// Edits a text mark in place, styled like the mark itself.
struct TextEditOverlay: View {
  @Bindable var store: Store
  let id: UUID
  let map: Mapper
  @FocusState private var focused: Bool

  var body: some View {
    if let i = store.index(id) {
      let m = store.shot.marks[i]
      let r = map.d(m.textRect)
      let k = map.k
      TextField("", text: Binding(get: { store.mark(id)?.text ?? "" },
                                  set: { if let j = store.index(id) { store.shot.marks[j].text = $0 } }),
                axis: .vertical)
        .textFieldStyle(.plain)
        .font(.system(size: m.fontSize * k, weight: .semibold))
        .foregroundStyle(m.filled ? m.ink.contrast : m.ink.color)
        .shadow(color: m.filled ? .clear : m.ink.contrast.opacity(0.75), radius: max(1, m.fontSize * 0.06 * k))
        .focused($focused)
        .onSubmit { store.commitText() }
        .frame(width: max(r.width + m.fontSize * k, 60), alignment: .leading)
        .padding(.horizontal, m.pad.width * k).padding(.vertical, m.pad.height * k)
        .background {
          if m.filled { RoundedRectangle(cornerRadius: m.fontSize * 0.3 * k).fill(m.ink.color) }
        }
        .overlay {
          RoundedRectangle(cornerRadius: 3).stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1, dash: [4, 3])).padding(-4)
        }
        .fixedSize(horizontal: false, vertical: true)
        .offset(x: r.minX, y: r.minY)
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onChange(of: focused) { _, now in if !now, store.editingText == id { store.commitText() } }
    }
  }
}
