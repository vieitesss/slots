// PROTOTYPE: throwaway. Our own Markup model (Codable, in image points, top-left origin) and its Canvas drawing.
// The image under the Markup is never changed; the same drawing code renders the editor and the flattened output.
import AppKit
import SwiftUI

enum Ink: String, Codable, CaseIterable {
  case red, orange, yellow, green, blue, purple, black, white

  var color: Color {
    switch self {
    case .red: Color(red: 1, green: 0.23, blue: 0.19)
    case .orange: Color(red: 1, green: 0.58, blue: 0)
    case .yellow: Color(red: 1, green: 0.84, blue: 0.04)
    case .green: Color(red: 0.2, green: 0.78, blue: 0.35)
    case .blue: Color(red: 0, green: 0.48, blue: 1)
    case .purple: Color(red: 0.69, green: 0.32, blue: 0.87)
    case .black: Color(white: 0.08)
    case .white: .white
    }
  }

  /// Text colour on a filled label, and the halo behind plain text.
  var contrast: Color {
    switch self {
    case .yellow, .white, .orange: Color(white: 0.08)
    default: .white
    }
  }
}

enum Weight: String, Codable, CaseIterable {
  case thin, medium, thick
  var index: Int { Self.allCases.firstIndex(of: self)! }
}

struct Mark: Codable, Identifiable, Equatable {
  enum Kind: String, Codable, CaseIterable { case rect, ellipse, line, arrow, text, pen, highlighter, loupe }
  enum Handle { case tl, t, tr, r, br, b, bl, l, start, end }

  var id = UUID()
  var kind: Kind
  /// Shapes, loupe: two opposite corners. Line, arrow: start and end. Text: top-left corner.
  var a: CGPoint
  var b: CGPoint
  /// Pen and highlighter only.
  var points: [CGPoint] = []
  var text = ""
  var ink: Ink
  var weight: Weight
  /// Rectangle, ellipse: opaque fill (the redaction tool). Text: a coloured label behind the text.
  var filled = false
  var zoom: CGFloat = 2
  var fontSize: CGFloat = 24

  static let fontSizes: [CGFloat] = [16, 24, 36]
  static let fillable: Set<Kind> = [.rect, .ellipse, .text]

  var lineWidth: CGFloat {
    switch kind {
    case .highlighter: [12, 20, 30][weight.index]
    case .loupe: [2, 3, 5][weight.index]
    default: [3, 5, 9][weight.index]
    }
  }

  var box: CGRect { CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)) }

  static func font(_ size: CGFloat) -> NSFont { .systemFont(ofSize: size, weight: .semibold) }
  var pad: CGSize { filled ? CGSize(width: fontSize * 0.4, height: fontSize * 0.18) : .zero }

  var textRect: CGRect {
    let t = text.isEmpty ? "M" : text
    let r = (t as NSString).boundingRect(with: CGSize(width: 10_000, height: 10_000),
                                         options: [.usesLineFragmentOrigin, .usesFontLeading],
                                         attributes: [.font: Self.font(fontSize)])
    return CGRect(x: a.x, y: a.y, width: ceil(r.width) + 2 * pad.width, height: ceil(r.height) + 2 * pad.height)
  }

  var pointsBox: CGRect {
    guard let f = points.first else { return box }
    var r = CGRect(origin: f, size: .zero)
    for p in points { r = r.union(CGRect(origin: p, size: .zero)) }
    return r
  }

  var bounds: CGRect {
    switch kind {
    case .text: textRect
    case .pen, .highlighter: pointsBox
    default: box
    }
  }

  func moved(by d: CGSize) -> Mark {
    var m = self
    m.a = a + d
    m.b = b + d
    m.points = points.map { $0 + d }
    return m
  }

  func isMeaningful(min: CGFloat) -> Bool {
    kind == .pen || kind == .highlighter || hypot(b.x - a.x, b.y - a.y) >= min
  }

  /// While drawing a new mark. `constrain` is Shift: squares, circles, 45° lines, straight strokes.
  mutating func extend(to p: CGPoint, constrain: Bool) {
    switch kind {
    case .pen, .highlighter:
      if constrain { points = [points[0], p] } else if let last = points.last, hypot(p.x - last.x, p.y - last.y) >= 0.75 { points.append(p) }
      b = p
    case .line, .arrow: b = constrain ? snap45(from: a, to: p) : p
    case .loupe: b = square(from: a, to: p)
    case .rect, .ellipse: b = constrain ? square(from: a, to: p) : p
    case .text: break
    }
  }

  func hit(_ p: CGPoint, tol: CGFloat) -> Bool {
    let w = lineWidth / 2 + tol
    switch kind {
    case .rect:
      let r = box
      if filled { return r.insetBy(dx: -tol, dy: -tol).contains(p) }
      return r.insetBy(dx: -w, dy: -w).contains(p) && !r.insetBy(dx: w, dy: w).contains(p)
    case .ellipse, .loupe:
      let r = box
      guard r.width > 0, r.height > 0 else { return false }
      let dx = (p.x - r.midX) / (r.width / 2), dy = (p.y - r.midY) / (r.height / 2)
      let v = (dx * dx + dy * dy).squareRoot()
      if filled || kind == .loupe { return v <= 1 + 2 * tol / min(r.width, r.height) }
      return abs(v - 1) * min(r.width, r.height) / 2 <= w
    case .line, .arrow: return segDist(p, a, b) <= w
    case .pen, .highlighter:
      if points.count == 1 { return hypot(p.x - points[0].x, p.y - points[0].y) <= w }
      return zip(points, points.dropFirst()).contains { segDist(p, $0, $1) <= w }
    case .text: return textRect.insetBy(dx: -tol, dy: -tol).contains(p)
    }
  }

  var handles: [(Handle, CGPoint)] {
    let r = bounds
    let corners: [(Handle, CGPoint)] = [(.tl, CGPoint(x: r.minX, y: r.minY)), (.tr, CGPoint(x: r.maxX, y: r.minY)),
                                        (.br, CGPoint(x: r.maxX, y: r.maxY)), (.bl, CGPoint(x: r.minX, y: r.maxY))]
    switch kind {
    case .line, .arrow: return [(.start, a), (.end, b)]
    case .text: return [(.br, CGPoint(x: r.maxX, y: r.maxY))]
    case .loupe, .pen, .highlighter: return corners
    case .rect, .ellipse:
      return corners + [(.t, CGPoint(x: r.midX, y: r.minY)), (.r, CGPoint(x: r.maxX, y: r.midY)),
                        (.b, CGPoint(x: r.midX, y: r.maxY)), (.l, CGPoint(x: r.minX, y: r.midY))]
    }
  }

  func handle(at p: CGPoint, tol: CGFloat) -> Handle? {
    handles.first { hypot($0.1.x - p.x, $0.1.y - p.y) <= tol }?.0
  }

  /// Resize from the mark as it was when the drag began. Shapes can flip past their opposite edge.
  func resized(_ h: Handle, to p: CGPoint, constrain: Bool) -> Mark {
    var m = self
    switch kind {
    case .line, .arrow:
      if h == .start { m.a = constrain ? snap45(from: b, to: p) : p } else { m.b = constrain ? snap45(from: a, to: p) : p }
    case .text:
      let r = textRect
      m.fontSize = min(max(fontSize * max(8, p.x - r.minX) / r.width, 8), 200)
    default:
      let r = bounds
      var x0 = r.minX, y0 = r.minY, x1 = r.maxX, y1 = r.maxY
      switch h {
      case .tl: x0 = p.x; y0 = p.y
      case .t: y0 = p.y
      case .tr: x1 = p.x; y0 = p.y
      case .r: x1 = p.x
      case .br: x1 = p.x; y1 = p.y
      case .b: y1 = p.y
      case .bl: x0 = p.x; y1 = p.y
      case .l: x0 = p.x
      default: break
      }
      let corner = [Handle.tl, .tr, .br, .bl].contains(h)
      if corner && (kind == .loupe || constrain) {
        let anchor = CGPoint(x: h == .tl || h == .bl ? r.maxX : r.minX, y: h == .tl || h == .tr ? r.maxY : r.minY)
        let q = square(from: anchor, to: p)
        (x0, x1) = h == .tl || h == .bl ? (q.x, anchor.x) : (anchor.x, q.x)
        (y0, y1) = h == .tl || h == .tr ? (q.y, anchor.y) : (anchor.y, q.y)
      }
      if kind == .pen || kind == .highlighter {
        let sx = r.width > 0.5 ? (x1 - x0) / r.width : 1, sy = r.height > 0.5 ? (y1 - y0) / r.height : 1
        m.points = points.map { CGPoint(x: x0 + ($0.x - r.minX) * sx, y: y0 + ($0.y - r.minY) * sy) }
      } else {
        m.a = CGPoint(x: x0, y: y0)
        m.b = CGPoint(x: x1, y: y1)
      }
    }
    return m
  }
}

extension Mark.Kind {
  var title: String {
    switch self {
    case .rect: "Rectangle"
    case .ellipse: "Ellipse"
    case .line: "Line"
    case .arrow: "Arrow"
    case .text: "Text"
    case .pen: "Pen"
    case .highlighter: "Highlighter"
    case .loupe: "Loupe"
    }
  }

  var symbol: String {
    switch self {
    case .rect: "rectangle"
    case .ellipse: "circle"
    case .line: "line.diagonal"
    case .arrow: "arrow.up.right"
    case .text: "textformat"
    case .pen: "pencil.tip"
    case .highlighter: "highlighter"
    case .loupe: "plus.magnifyingglass"
    }
  }

  /// Every key sits under the left hand so the right hand stays on the mouse.
  var key: String {
    switch self {
    case .rect: "r"
    case .ellipse: "e"
    case .line: "s"  // straight
    case .arrow: "a"
    case .text: "t"
    case .pen: "d"  // draw
    case .highlighter: "f"
    case .loupe: "z"  // zoom
    }
  }
}

// MARK: - Geometry

func + (p: CGPoint, d: CGSize) -> CGPoint { CGPoint(x: p.x + d.width, y: p.y + d.height) }

func segDist(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
  let dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy
  let t = l2 == 0 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2))
  return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
}

func snap45(from a: CGPoint, to p: CGPoint) -> CGPoint {
  let len = hypot(p.x - a.x, p.y - a.y)
  let ang = (atan2(p.y - a.y, p.x - a.x) / (.pi / 4)).rounded() * (.pi / 4)
  return CGPoint(x: a.x + len * cos(ang), y: a.y + len * sin(ang))
}

func square(from a: CGPoint, to p: CGPoint) -> CGPoint {
  let d = max(abs(p.x - a.x), abs(p.y - a.y))
  return CGPoint(x: a.x + (p.x < a.x ? -d : d), y: a.y + (p.y < a.y ? -d : d))
}

/// Image points to display points and back. `k` is display points per image point; `o` is the crop origin.
struct Mapper {
  var k: CGFloat
  var o: CGPoint
  func d(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - o.x) * k, y: (p.y - o.y) * k) }
  func d(_ r: CGRect) -> CGRect { CGRect(origin: d(r.origin), size: CGSize(width: r.width * k, height: r.height * k)) }
  func i(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x / k + o.x, y: p.y / k + o.y) }
}

// MARK: - Drawing

/// Draws Markup. Used by the editor and, at k = 1, by the flattened output.
struct MarkupCanvas: View {
  let marks: [Mark]
  let map: Mapper
  let image: NSImage
  let imageSize: CGSize
  var hidden: UUID?

  var body: some View {
    Canvas { ctx, _ in
      let img = marks.contains { $0.kind == .loupe } ? ctx.resolve(Image(nsImage: image)) : nil
      for m in marks where m.id != hidden { Draw.mark(m, &ctx, map, image: img, imageSize: imageSize) }
    }
    .allowsHitTesting(false)
  }
}

enum Draw {
  static func mark(_ m: Mark, _ ctx: inout GraphicsContext, _ map: Mapper, image: GraphicsContext.ResolvedImage?, imageSize: CGSize) {
    let k = map.k
    let w = m.lineWidth * k
    let color = m.ink.color
    let stroke = StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round)
    var c = ctx
    // A soft shadow lifts Markup off any background, light or dark.
    if m.kind != .highlighter { c.addFilter(.shadow(color: .black.opacity(0.28), radius: 2 * k, x: 0, y: 1 * k)) }
    switch m.kind {
    case .rect:
      let path = Path(roundedRect: map.d(m.box), cornerRadius: 2 * k)
      if m.filled { c.fill(path, with: .color(color)) } else { c.stroke(path, with: .color(color), style: stroke) }
    case .ellipse:
      let path = Path(ellipseIn: map.d(m.box))
      if m.filled { c.fill(path, with: .color(color)) } else { c.stroke(path, with: .color(color), style: stroke) }
    case .line:
      c.stroke(Path { $0.move(to: map.d(m.a)); $0.addLine(to: map.d(m.b)) }, with: .color(color), style: stroke)
    case .arrow:
      arrow(map.d(m.a), map.d(m.b), w: w, k: k, color: color, &c)
    case .pen:
      c.stroke(smooth(m.points.map(map.d)), with: .color(color), style: stroke)
    case .highlighter:
      c.stroke(smooth(m.points.map(map.d)), with: .color(color.opacity(0.4)), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
    case .text:
      let r = map.d(m.textRect)
      if m.filled {
        c.fill(Path(roundedRect: r, cornerRadius: m.fontSize * 0.3 * k), with: .color(color))
      }
      var t = ctx
      t.addFilter(.shadow(color: (m.filled ? Color.black.opacity(0.28) : m.ink.contrast.opacity(0.75)), radius: max(1, m.fontSize * 0.06 * k)))
      let text = Text(m.text).font(.system(size: m.fontSize * k, weight: .semibold)).foregroundStyle(m.filled ? m.ink.contrast : color)
      t.draw(text, at: CGPoint(x: r.minX + m.pad.width * k, y: r.minY + m.pad.height * k), anchor: .topLeading)
    case .loupe:
      let r = map.d(m.box)
      guard r.width > 1, let image else { return }
      c.fill(Path(ellipseIn: r), with: .color(.white))
      var lens = ctx
      lens.clip(to: Path(ellipseIn: r))
      // The loupe magnifies what sits under its own centre.
      let full = CGRect(origin: map.d(.zero), size: CGSize(width: imageSize.width * k, height: imageSize.height * k))
      let z = m.zoom
      lens.draw(image, in: CGRect(x: r.midX + (full.minX - r.midX) * z, y: r.midY + (full.minY - r.midY) * z,
                                  width: full.width * z, height: full.height * z))
      ctx.stroke(Path(ellipseIn: r), with: .color(color), lineWidth: w)
    }
  }

  static func arrow(_ a: CGPoint, _ b: CGPoint, w: CGFloat, k: CGFloat, color: Color, _ c: inout GraphicsContext) {
    let len = hypot(b.x - a.x, b.y - a.y)
    guard len > 0.5 else { return }
    let ux = (b.x - a.x) / len, uy = (b.y - a.y) / len
    let head = min(max(w * 3.2, 12 * k), len * 0.7)
    let half = head * 0.55
    let base = CGPoint(x: b.x - ux * head, y: b.y - uy * head)
    let shaftEnd = CGPoint(x: b.x - ux * head * 0.6, y: b.y - uy * head * 0.6)
    c.stroke(Path { $0.move(to: a); $0.addLine(to: shaftEnd) }, with: .color(color), style: StrokeStyle(lineWidth: w, lineCap: .round))
    let tri = Path {
      $0.move(to: b)
      $0.addLine(to: CGPoint(x: base.x - uy * half, y: base.y + ux * half))
      $0.addLine(to: CGPoint(x: base.x + uy * half, y: base.y - ux * half))
      $0.closeSubpath()
    }
    c.fill(tri, with: .color(color))
    c.stroke(tri, with: .color(color), style: StrokeStyle(lineWidth: max(1, w * 0.4), lineJoin: .round))
  }

  static func smooth(_ pts: [CGPoint]) -> Path {
    var p = Path()
    guard let f = pts.first else { return p }
    p.move(to: f)
    if pts.count < 3 {
      if pts.count == 1 { p.addLine(to: f) } else { p.addLine(to: pts[1]) }
      return p
    }
    for i in 1..<(pts.count - 1) {
      p.addQuadCurve(to: CGPoint(x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2), control: pts[i])
    }
    p.addLine(to: pts[pts.count - 1])
    return p
  }
}
