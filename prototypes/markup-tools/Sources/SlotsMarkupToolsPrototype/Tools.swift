// PROTOTYPE: throwaway. The tool column and the three places style lives: a popover (A, C), a palette in the column (B),
// and a bar at the selected mark (C).
import SwiftUI

struct ToolColumn: View {
  @Bindable var store: Store

  var body: some View {
    let tools = store.variant == .B ? Tool.drawing : [Tool.select] + Tool.drawing
    VStack(spacing: 2) {
      ForEach(tools, id: \.self) { t in ToolButton(store: store, tool: t) }
      Divider().frame(width: 24).padding(.vertical, 3)
      if store.variant == .B {
        InlinePalette(store: store)
      } else {
        Swatch(store: store)
      }
      Divider().frame(width: 24).padding(.vertical, 3)
      Button { store.toggleCrop() } label: {
        Image(systemName: "crop").font(.system(size: 14, weight: .medium)).frame(width: 34, height: 32)
          .foregroundStyle(store.cropping ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain).help("Crop (C). Keeps the whole image underneath.")
    }
    .padding(.vertical, 6)
    .frame(width: Layout.column)
    .glassEffect(in: RoundedRectangle(cornerRadius: 23))
  }
}

struct ToolButton: View {
  @Bindable var store: Store
  let tool: Tool

  var body: some View {
    let on = store.tool == tool
    let locked = on && store.variant == .C && store.toolLocked
    Button { store.pick(tool) } label: {
      Image(systemName: tool.symbol).font(.system(size: 14, weight: .medium))
        .frame(width: 34, height: 32)
        .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        .background { if on { RoundedRectangle(cornerRadius: 9).fill(.tint.opacity(locked ? 0.32 : 0.18)) } }
        .overlay(alignment: .bottomTrailing) {
          if locked { Image(systemName: "lock.fill").font(.system(size: 7, weight: .bold)).foregroundStyle(.tint).padding(3) }
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(help)
  }

  var help: String {
    let k = tool.key.uppercased()
    if store.variant == .C && tool != .select { return "\(tool.title) (\(k)). Press again to keep it on." }
    return "\(tool.title) (\(k))"
  }
}

/// A and C: the current colour; opens the style popover.
struct Swatch: View {
  @Bindable var store: Store

  var body: some View {
    let s = store.shownStyle
    Button { store.stylePopover.toggle() } label: {
      Circle().fill(s.ink.color)
        .overlay(Circle().stroke(.white.opacity(0.85), lineWidth: 2))
        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
        .frame(width: 20, height: 20).frame(width: 34, height: 32).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(store.selection == nil ? "Style for the next \(store.styleKind.title.lowercased())" : "Style of the selected mark")
    .popover(isPresented: $store.stylePopover, arrowEdge: .trailing) { StylePanel(store: store).padding(14) }
  }
}

/// Inks, weights, fill, and zoom laid out in a block: the popover's content.
struct StylePanel: View {
  @Bindable var store: Store

  var body: some View {
    let s = store.shownStyle
    let kind = store.styleKind
    VStack(alignment: .leading, spacing: 12) {
      Text(store.selectedMark.map { "Selected \($0.kind.title.lowercased())" } ?? "Next \(kind.title.lowercased())")
        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
      LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 6), count: 4), spacing: 6) {
        ForEach(Ink.allCases, id: \.self) { i in InkDot(ink: i, on: s.ink == i, size: 22) { store.setInk(i) } }
      }
      HStack(spacing: 6) {
        ForEach(Weight.allCases, id: \.self) { w in WeightButton(weight: w, on: s.weight == w, text: kind == .text) { store.setWeight(w) } }
      }
      if Mark.fillable.contains(kind) {
        Toggle(isOn: Binding(get: { s.filled }, set: { store.setFilled($0) })) {
          Text(kind == .text ? "Label background" : "Filled (hides what is under it)")
        }
        .toggleStyle(.checkbox)
      }
      if kind == .loupe {
        HStack(spacing: 6) {
          Text("Loupe zoom").foregroundStyle(.secondary)
          ForEach([CGFloat(1.5), 2, 3, 4], id: \.self) { z in
            Button(Self.zoomText(z)) { store.setZoom(z) }
              .buttonStyle(.plain).padding(.horizontal, 7).padding(.vertical, 3)
              .background(Capsule().fill(s.zoom == z ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.quaternary)))
          }
        }
      }
    }
    .frame(width: 150, alignment: .leading)
  }

  static func zoomText(_ z: CGFloat) -> String { z == z.rounded() ? "\(Int(z))×" : String(format: "%.1f×", z) }
}

/// B: everything in the column, always visible.
struct InlinePalette: View {
  @Bindable var store: Store

  var body: some View {
    let s = store.shownStyle
    let kind = store.styleKind
    VStack(spacing: 4) {
      Grid(horizontalSpacing: 4, verticalSpacing: 4) {
        ForEach(0..<4, id: \.self) { r in
          GridRow {
            ForEach(0..<2, id: \.self) { c in
              let i = Ink.allCases[r * 2 + c]
              InkDot(ink: i, on: s.ink == i, size: 13) { store.setInk(i) }
            }
          }
        }
      }
      .padding(.bottom, 2)
      ForEach(Weight.allCases, id: \.self) { w in
        WeightButton(weight: w, on: s.weight == w, text: kind == .text, compact: true) { store.setWeight(w) }
      }
      if Mark.fillable.contains(kind) {
        Button { store.setFilled(!s.filled) } label: {
          Image(systemName: s.filled ? "square.fill" : "square").font(.system(size: 13)).frame(width: 34, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(kind == .text ? "Label background" : "Filled (hides what is under it)")
      }
      if kind == .loupe {
        Button(StylePanel.zoomText(s.zoom)) { store.setZoom(Self.nextZoom(s.zoom)) }
          .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).frame(width: 34, height: 24).help("Loupe zoom")
      }
    }
  }

  static func nextZoom(_ z: CGFloat) -> CGFloat {
    let all: [CGFloat] = [1.5, 2, 3, 4]
    return all[((all.firstIndex(of: z) ?? 0) + 1) % all.count]
  }
}

/// C: a small glass bar that sits at the selected mark.
struct ContextBar: View {
  @Bindable var store: Store
  let mark: Mark

  var body: some View {
    let s = store.shownStyle
    HStack(spacing: 4) {
      ForEach(Ink.allCases, id: \.self) { i in InkDot(ink: i, on: s.ink == i, size: 15) { store.setInk(i) } }
      Divider().frame(height: 18).padding(.horizontal, 3)
      ForEach(Weight.allCases, id: \.self) { w in
        WeightButton(weight: w, on: s.weight == w, text: mark.kind == .text, compact: true) { store.setWeight(w) }
      }
      if Mark.fillable.contains(mark.kind) {
        Button { store.setFilled(!s.filled) } label: {
          Image(systemName: s.filled ? "square.fill" : "square").frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
      if mark.kind == .loupe {
        Button(StylePanel.zoomText(s.zoom)) { store.setZoom(InlinePalette.nextZoom(s.zoom)) }
          .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).frame(width: 30, height: 24)
      }
      Divider().frame(height: 18).padding(.horizontal, 3)
      Button { store.deleteSelection() } label: {
        Image(systemName: "trash").frame(width: 24, height: 24).contentShape(Rectangle())
      }
      .buttonStyle(.plain).help("Delete (⌫)")
    }
    .padding(.horizontal, 10).padding(.vertical, 5)
    .glassEffect(in: Capsule())
    .fixedSize()
  }
}

struct InkDot: View {
  let ink: Ink
  let on: Bool
  let size: CGFloat
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Circle().fill(ink.color)
        .overlay(Circle().stroke(.black.opacity(0.15), lineWidth: 0.5))
        .frame(width: size, height: size)
        .padding(2.5)
        .overlay(Circle().stroke(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2))
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .help(ink.rawValue.capitalized)
  }
}

struct WeightButton: View {
  let weight: Weight
  let on: Bool
  /// Text marks read the weight as a font size.
  var text = false
  var compact = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Group {
        if text {
          Text("A").font(.system(size: [10, 13, 17][weight.index], weight: .semibold))
        } else {
          Capsule().frame(width: compact ? 16 : 20, height: [2, 4, 7][weight.index])
        }
      }
      .frame(width: compact ? 30 : 44, height: compact ? 22 : 26)
      .background(RoundedRectangle(cornerRadius: 6).fill(on ? AnyShapeStyle(.tint.opacity(0.22)) : AnyShapeStyle(.clear)))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(text ? "Size: \(["small", "medium", "large"][weight.index])" : "Weight: \(weight.rawValue)")
  }
}
