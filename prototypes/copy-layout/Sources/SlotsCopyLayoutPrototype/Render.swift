// PROTOTYPE: throwaway. Draws the copy outputs exactly as specified in
// "What exactly gets copied for a shot and for a slot?" (issue #6).
import AppKit

struct Shot: Identifiable {
  let id = UUID()
  var image: CGImage
  var comment: String
  var source: String

  var hasComment: Bool { !comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  var longEdge: Int { max(image.width, image.height) }
}

/// One output file: the PNG the clipboard item points at.
struct Output: Identifiable {
  let id = UUID()
  var image: CGImage
  var fileName: String
}

/// Knobs exposed in the UI so a hand test can try other values.
struct Tuning {
  var minBandWidth = 800          // narrower Shots get a band this wide
  var targetAspect = 1.6          // combined image aims for about 16:10
  var minFont: CGFloat = 32       // px
  var fontDivisor: CGFloat = 48   // font = max(minFont, long edge / divisor)
}

enum Render {
  static let paper = CGColor(srgbRed: 0.965, green: 0.962, blue: 0.950, alpha: 1)
  static let rule = CGColor(srgbRed: 0.80, green: 0.80, blue: 0.78, alpha: 1)
  static let ink = NSColor(srgbRed: 0.09, green: 0.09, blue: 0.10, alpha: 1)
  static let labelInk = NSColor(srgbRed: 0.30, green: 0.30, blue: 0.33, alpha: 1)

  static func fontSize(longEdge: Int, _ t: Tuning) -> CGFloat {
    max(t.minFont, (CGFloat(longEdge) / t.fontDivisor).rounded())
  }

  // MARK: Text

  static func font(_ size: CGFloat, bold: Bool = false) -> NSFont {
    NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
  }

  static func paragraph() -> NSParagraphStyle {
    let p = NSMutableParagraphStyle()
    p.lineBreakMode = .byWordWrapping
    p.lineHeightMultiple = 1.12
    return p
  }

  /// `x/y` in bold (if given), then the Comment with its own line breaks and indentation.
  static func entry(label: String?, comment: String, size: CGFloat) -> NSAttributedString {
    let s = NSMutableAttributedString()
    let p = paragraph()
    if let label {
      s.append(NSAttributedString(string: label, attributes: [.font: font(size, bold: true), .foregroundColor: labelInk, .paragraphStyle: p]))
      if !comment.isEmpty { s.append(NSAttributedString(string: "\n")) }
    }
    let body = comment.replacingOccurrences(of: "\t", with: "    ")
    s.append(NSAttributedString(string: body, attributes: [.font: font(size), .foregroundColor: ink, .paragraphStyle: p]))
    return s
  }

  static func height(_ text: NSAttributedString, width: CGFloat) -> CGFloat {
    let r = text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                              options: [.usesLineFragmentOrigin, .usesFontLeading])
    return ceil(r.height)
  }

  // MARK: Canvas

  /// A bitmap where 1 point = 1 pixel and y grows downwards.
  static func canvas(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: 1, y: -1)
    ctx.interpolationQuality = .high
    ctx.setShouldSmoothFonts(false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    ctx.setFillColor(paper)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    draw(ctx)
    NSGraphicsContext.restoreGraphicsState()
    return ctx.makeImage()!
  }

  static func drawImage(_ img: CGImage, at origin: CGPoint) {
    NSImage(cgImage: img, size: CGSize(width: img.width, height: img.height))
      .draw(in: CGRect(origin: origin, size: CGSize(width: img.width, height: img.height)),
            from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
  }

  // MARK: One Shot with a band

  /// Copy (and each file of a per-file Copy Slot): the image with a Comment band below.
  /// `label` is nil for a single-Shot copy. No label and no Comment gives the plain image.
  static func banded(_ shot: Shot, label: String?, _ t: Tuning) -> CGImage {
    let comment = shot.hasComment ? shot.comment : ""
    if label == nil && comment.isEmpty { return shot.image }
    let fs = fontSize(longEdge: shot.longEdge, t)
    let w = max(shot.image.width, t.minBandWidth)
    let pad = fs
    let text = entry(label: label, comment: comment, size: fs)
    let textH = height(text, width: CGFloat(w) - 2 * pad)
    let bandH = Int(textH + 2 * pad)
    let h = shot.image.height + bandH
    return canvas(w, h) { ctx in
      drawImage(shot.image, at: CGPoint(x: (w - shot.image.width) / 2, y: 0))
      ctx.setFillColor(rule)
      ctx.fill(CGRect(x: 0, y: shot.image.height, width: w, height: max(1, Int(fs / 16))))
      text.draw(with: CGRect(x: pad, y: CGFloat(shot.image.height) + pad, width: CGFloat(w) - 2 * pad, height: textH + 4),
                options: [.usesLineFragmentOrigin, .usesFontLeading])
    }
  }

  // MARK: Combined Slot image

  struct Placement { var index: Int; var rect: CGRect }
  struct Layout { var width: Int; var height: Int; var shotsBottom: Int; var placements: [Placement]; var band: NSAttributedString?; var fs: CGFloat; var rows: Int }

  /// Shots fill rows left to right, each at its own scale; the row width is picked so the
  /// whole image (band included) lands closest to the target aspect.
  static func combinedLayout(_ shots: [Shot], _ t: Tuning) -> Layout {
    var fs = t.minFont
    var best = layout(shots, fs: fs, t)
    // Font depends on the long edge, which depends on the font: settle in a couple of passes.
    for _ in 0..<3 {
      let next = fontSize(longEdge: max(best.width, best.height), t)
      if next == fs { break }
      fs = next
      best = layout(shots, fs: fs, t)
    }
    return best
  }

  private static func layout(_ shots: [Shot], fs: CGFloat, _ t: Tuning) -> Layout {
    let n = shots.count
    let gap = Int(fs * 1.25)
    let margin = Int(fs)
    let labelH = Int(ceil(fs * 1.5))
    let widths = shots.map(\.image.width)

    // Candidate content widths: every contiguous run of Shots laid side by side.
    var candidates = Set<Int>()
    let maxW = widths.max() ?? 0
    for i in 0..<n {
      var run = 0
      for j in i..<n {
        run += widths[j] + (j > i ? gap : 0)
        if run >= maxW { candidates.insert(run) }
      }
    }

    let total = shots.count
    var entries: [NSAttributedString] = []
    for (i, s) in shots.enumerated() where s.hasComment {
      entries.append(entry(label: "\(i + 1)/\(total)", comment: s.comment, size: fs))
    }
    let band: NSAttributedString? = entries.isEmpty ? nil : entries.dropFirst().reduce(into: NSMutableAttributedString(attributedString: entries[0])) {
      $0.append(NSAttributedString(string: "\n\n", attributes: [.font: font(fs)]))
      $0.append($1)
    }

    var best: Layout?
    var bestScore = Double.infinity
    for limit in candidates.sorted() {
      var placements: [Placement] = []
      var x = 0, y = margin, rowH = 0, contentW = 0, rows = 1
      for (i, s) in shots.enumerated() {
        let w = s.image.width, h = s.image.height
        if x > 0 && x + gap + w > limit {
          y += rowH + gap
          x = 0; rowH = 0; rows += 1
        }
        let left = x == 0 ? 0 : x + gap
        placements.append(Placement(index: i, rect: CGRect(x: margin + left, y: y + labelH, width: w, height: h)))
        x = left + w
        rowH = max(rowH, labelH + h)
        contentW = max(contentW, x)
      }
      let canvasW = max(contentW + 2 * margin, t.minBandWidth)
      let shotsBottom = y + rowH + margin
      var bandH = 0
      if let band { bandH = Int(height(band, width: CGFloat(canvasW) - 2 * fs) + 2 * fs) }
      let canvasH = shotsBottom + bandH
      let score = abs(log(Double(canvasW) / Double(canvasH) / t.targetAspect))
      if score < bestScore - 1e-9 {
        bestScore = score
        // Centre each row horizontally inside the canvas.
        var centred = placements
        let rowYs = Set(placements.map { $0.rect.minY })
        for ry in rowYs {
          let idx = centred.indices.filter { centred[$0].rect.minY == ry }
          let rowW = (centred[idx.last!].rect.maxX - centred[idx.first!].rect.minX)
          let shift = (CGFloat(canvasW) - rowW) / 2 - centred[idx.first!].rect.minX
          for k in idx { centred[k].rect.origin.x += shift.rounded() }
        }
        best = Layout(width: canvasW, height: canvasH, shotsBottom: shotsBottom, placements: centred, band: band, fs: fs, rows: rows)
      }
    }
    return best!
  }

  static func combined(_ shots: [Shot], _ t: Tuning) -> (CGImage, Layout) {
    let L = combinedLayout(shots, t)
    let total = shots.count
    let img = canvas(L.width, L.height) { ctx in
      for p in L.placements {
        let label = NSAttributedString(string: "\(p.index + 1)/\(total)",
                                       attributes: [.font: font(L.fs, bold: true), .foregroundColor: labelInk])
        label.draw(at: CGPoint(x: p.rect.minX, y: p.rect.minY - ceil(L.fs * 1.4)))
        drawImage(shots[p.index].image, at: p.rect.origin)
        // Hairline so a Shot with a light edge doesn't melt into the paper.
        ctx.setStrokeColor(rule)
        ctx.setLineWidth(max(1, L.fs / 24))
        ctx.stroke(p.rect.insetBy(dx: -0.5, dy: -0.5))
      }
      if let band = L.band {
        ctx.setFillColor(rule)
        ctx.fill(CGRect(x: 0, y: L.shotsBottom, width: L.width, height: max(1, Int(L.fs / 16))))
        let w = CGFloat(L.width) - 2 * L.fs
        band.draw(with: CGRect(x: L.fs, y: CGFloat(L.shotsBottom) + L.fs, width: w, height: height(band, width: w) + 4),
                  options: [.usesLineFragmentOrigin, .usesFontLeading])
      }
    }
    return (img, L)
  }

  // MARK: Text copies

  static func slotComments(_ shots: [Shot]) -> String {
    shots.enumerated().filter { $0.element.hasComment }
      .map { "\($0.offset + 1)/\(shots.count)\n\($0.element.comment)" }
      .joined(separator: "\n\n")
  }

  // MARK: Downscale (what a chat does to a big image)

  static func shrink(_ img: CGImage, longEdge target: Int) -> CGImage {
    let le = max(img.width, img.height)
    guard le > target else { return img }
    let s = Double(target) / Double(le)
    let w = Int((Double(img.width) * s).rounded()), h = Int((Double(img.height) * s).rounded())
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()!
  }

  static func png(_ img: CGImage) -> Data {
    NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!
  }
}
