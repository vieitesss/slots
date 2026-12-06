// PROTOTYPE: throwaway. Everything the Shot passes through, drawn on one full-screen stage.
import SwiftUI

/// Moves its content from `from` to `to` as `t` goes 0 → 1: size and corner radius blend,
/// the centre follows a curve that bulges upward by `arc`, `lift` raises it mid-flight, `fade` dissolves the end.
struct Flight: ViewModifier, Animatable {
  var t: CGFloat
  let from: CGRect, to: CGRect
  let arc: CGFloat, lift: CGFloat
  let r0: CGFloat, r1: CGFloat
  let fade: Bool

  var animatableData: CGFloat {
    get { t }
    set { t = newValue }
  }

  func body(content: Content) -> some View {
    let u = t
    let w = max(1, from.width + (to.width - from.width) * u)
    let h = max(1, from.height + (to.height - from.height) * u)
    let a = CGPoint(x: from.midX, y: from.midY), b = CGPoint(x: to.midX, y: to.midY)
    let dx = b.x - a.x, dy = b.y - a.y, d = max(hypot(dx, dy), 0.001)
    // Perpendicular to the straight path, flipped to point up the screen.
    var n = CGPoint(x: -dy / d, y: dx / d)
    if n.y > 0 { n = CGPoint(x: -n.x, y: -n.y) }
    let c = CGPoint(x: (a.x + b.x) / 2 + n.x * arc * d, y: (a.y + b.y) / 2 + n.y * arc * d)
    let p = CGPoint(x: (1 - u) * (1 - u) * a.x + 2 * (1 - u) * u * c.x + u * u * b.x,
                    y: (1 - u) * (1 - u) * a.y + 2 * (1 - u) * u * c.y + u * u * b.y)
    let up = lift * sin(.pi * min(max(u, 0), 1))
    let r = max(0, r0 + (r1 - r0) * u)
    let s = min(max((u - 0.5) / 0.5, 0), 1)
    return content
      .frame(width: w, height: h)
      .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
      .shadow(color: .black.opacity(0.18 + 0.17 * up), radius: 4 + 22 * up, y: 2 + 12 * up)
      .scaleEffect(1 + 0.06 * up)
      .opacity(fade ? 1 - s * s * (3 - 2 * s) : 1)
      .position(p)
  }
}

struct StageView: View {
  @Bindable var stage: Stage

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.clear
      if let shot = stage.shot {
        glass
        editorChrome(shot)
        Image(nsImage: shot.image)
          .resizable()
          .onTapGesture { stage.openEditor() }
          .modifier(Flight(t: stage.t, from: stage.from, to: stage.to, arc: stage.arc, lift: stage.lift,
                           r0: stage.r0, r1: stage.r1, fade: stage.fade))
          .opacity(stage.shotAlpha)
          .onAppear { stage.runPending() }
          .id(stage.flightID)
        if stage.phase == .preview { previewChrome }
      }
    }
    .coordinateSpace(.named("stage"))
    .ignoresSafeArea()
  }

  /// One glass surface: the Preview card, later the editor sheet.
  var glass: some View {
    let g = stage.glassRect
    return Color.clear
      .frame(width: max(1, g.width), height: max(1, g.height))
      .glassEffect(.regular, in: RoundedRectangle(cornerRadius: stage.glassRadius, style: .continuous))
      .position(x: g.midX, y: g.midY)
      .opacity(stage.glassAlpha)
      .allowsHitTesting(false)
  }

  // MARK: Preview

  var previewChrome: some View {
    let thumb = stage.thumbRect, card = stage.cardRect
    return ZStack(alignment: .topLeading) {
      Capsule().fill(.white.opacity(0.9))
        .frame(width: max(0, (thumb.width - 16) * stage.fraction), height: 3)
        .offset(x: thumb.minX + 8, y: thumb.maxY - 9)
        .opacity(stage.hovering ? 0 : 1)
        .allowsHitTesting(false)
      HStack {
        IconButton(symbol: "xmark", help: "Discard") { stage.leave(.discard, how: "Discarded from Preview") }
        Spacer()
        IconButton(symbol: "doc.on.doc", help: "Copy and file") {
          stage.copy()
          stage.leave(.file(stage.current), how: "Copied from Preview")
        }
      }
      .padding(6)
      .frame(width: thumb.width)
      .offset(x: thumb.minX, y: thumb.minY)
      .opacity(stage.hovering ? 1 : 0)
      HStack(spacing: 6) {
        ForEach(0..<5, id: \.self) { i in
          let b = Button { stage.leave(.file(i), how: "Filed from Preview") } label: {
            Text("\(i + 1)").font(.callout.weight(.semibold).monospacedDigit()).frame(width: 14)
          }
          .help(stage.names[i])
          if i == stage.current { b.buttonStyle(.glassProminent) } else { b.buttonStyle(.glass) }
        }
      }
      .frame(width: 190, alignment: .trailing)
      .offset(x: card.maxX - 190, y: card.maxY + 8 + (stage.hovering ? 0 : -6))
      .opacity(stage.hovering ? 1 : 0)
    }
  }

  // MARK: Editor (variant A of the editor layout)

  /// Laid out whenever there is a Shot, so its frame is known before the Shot arrives; shown in pieces.
  func editorChrome(_ shot: Shot) -> some View {
    let pane = stage.editorPane, v = stage.visible
    let on = stage.phase == .editor || stage.phase == .toEditor
    return VStack(spacing: 12) {
      Color.clear.frame(width: stage.editorShotSize.width, height: stage.editorShotSize.height)
      CommentField(shot: shot, width: pane)
        .opacity(stage.commentOn ? 1 : 0)
        .offset(y: stage.commentOn ? 0 : -8)
      HStack(spacing: 8) {
        SlotChips(stage: stage, names: pane >= 600)
        Spacer(minLength: 8)
        IconButton(symbol: "doc.on.doc", help: "Copy and file (⌘C)") {
          stage.copy()
          stage.leave(.file(stage.destination), how: "Copied from editor")
        }
        IconButton(symbol: "trash", help: "Discard (⌘⌫)") { stage.leave(.discard, how: "Discarded from editor") }
        Button { stage.leave(.file(stage.destination), how: "Done") } label: { Text("Done").padding(.horizontal, 6) }
          .buttonStyle(.glassProminent)
          .help("Save to \(stage.names[stage.destination]) (⌘↩)")
      }
      .frame(width: pane)
      .opacity(stage.rowOn ? 1 : 0)
      .offset(y: stage.rowOn ? 0 : -8)
    }
    .padding(14)
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("stage")) } action: { stage.sheetMeasured($0) }
    .overlay(alignment: .topLeading) {
      ToolColumn(stage: stage)
        .offset(x: -(46 + 14) + (stage.toolsOn ? 0 : 24))
        .opacity(stage.toolsOn ? 1 : 0)
    }
    .background { if on { shortcuts } }
    .frame(width: v.width, alignment: .top)
    .padding(.leading, v.minX)
    .padding(.top, v.minY + 24)
    .allowsHitTesting(stage.phase == .editor)
  }

  var shortcuts: some View {
    ZStack {
      Button("") { stage.leave(.file(stage.destination), how: "Done") }.keyboardShortcut(.return, modifiers: .command)
      Button("") { stage.leave(.discard, how: "Discarded from editor") }.keyboardShortcut(.delete, modifiers: .command)
      ForEach(0..<5, id: \.self) { i in
        Button("") { stage.destination = i }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
      }
    }
    .opacity(0)
    .frame(width: 0, height: 0)
  }
}

struct ToolColumn: View {
  @Bindable var stage: Stage
  static let tools = ["cursorarrow", "rectangle", "circle", "line.diagonal", "arrow.up.right", "textformat", "pencil.tip", "highlighter"]

  var body: some View {
    VStack(spacing: 2) {
      ForEach(Self.tools.indices, id: \.self) { i in
        let on = stage.tool == i
        Button { stage.tool = i } label: {
          Image(systemName: Self.tools[i]).font(.system(size: 14, weight: .medium))
            .frame(width: 34, height: 32)
            .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .background { if on { RoundedRectangle(cornerRadius: 9).fill(.tint.opacity(0.18)) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
      Circle().fill(.red).overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 2)).frame(width: 18, height: 18).padding(.vertical, 7)
      Divider().frame(width: 24).padding(.bottom, 2)
      Image(systemName: "crop").font(.system(size: 14, weight: .medium)).frame(width: 34, height: 32)
    }
    .padding(.vertical, 6)
    .frame(width: 46)
    .glassEffect(in: RoundedRectangle(cornerRadius: 23))
  }
}

struct CommentField: View {
  @Bindable var shot: Shot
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
    let t = text.isEmpty || text.hasSuffix("\n") ? text + " " : text
    let r = (t as NSString).boundingRect(with: CGSize(width: width - 14, height: .greatestFiniteMagnitude),
                                         options: [.usesLineFragmentOrigin, .usesFontLeading],
                                         attributes: [.font: NSFont.systemFont(ofSize: size)])
    return min(max(ceil(r.height), line * 2), line * 6) + 4
  }
}

struct IconButton: View {
  let symbol: String
  let help: String
  let action: () -> Void

  var body: some View {
    Button(action: action) { Image(systemName: symbol).frame(width: 18, height: 18) }.buttonStyle(.glass).help(help)
  }
}

struct SlotChips: View {
  @Bindable var stage: Stage
  var names = true

  var body: some View {
    HStack(spacing: 2) {
      ForEach(0..<5, id: \.self) { i in
        let on = stage.destination == i
        HStack(spacing: 5) {
          Text("\(i + 1)").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(names ? .tertiary : .primary)
          if names { Text(stage.names[i]).font(.callout.weight(on ? .semibold : .regular)).lineLimit(1).fixedSize() }
          if stage.current == i { Circle().fill(.tint).frame(width: 5, height: 5) }
        }
        .foregroundStyle(on ? .primary : .secondary)
        .padding(.horizontal, names ? 10 : 8).padding(.vertical, 5)
        .background { if on { Capsule().fill(.quaternary) } }
        .contentShape(Capsule())
        .onTapGesture { stage.destination = i }
        .help("\(stage.names[i]) (⌘\(i + 1))")
      }
    }
    .animation(.snappy, value: stage.destination)
  }
}
