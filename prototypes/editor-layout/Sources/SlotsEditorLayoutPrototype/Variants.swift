// PROTOTYPE: throwaway. Four editor layouts. All share: Shot centred near the top, Comment below, Markup tools in a column on the left.
// They disagree on the surface behind the parts and on where the controls live.
import SwiftUI

struct EditorRoot: View {
  @Bindable var store: Store
  let area: CGSize

  var body: some View {
    ZStack(alignment: .top) {
      if store.variant == .B { Color.black.opacity(0.35).ignoresSafeArea() }
      Group {
        switch store.variant {
        case .A: EditorA(store: store, area: area)
        case .B: EditorB(store: store, area: area)
        case .C: EditorC(store: store, area: area)
        case .D: EditorD(store: store, area: area)
        }
      }
      .padding(.top, Layout.top)
    }
    .frame(width: area.width, height: area.height, alignment: .top)
    .background(KeyShortcuts(store: store))
  }
}

// MARK: - A: one glass sheet, actions in a row under the Comment

struct EditorA: View {
  @Bindable var store: Store
  let area: CGSize

  var body: some View {
    let l = Layout(content: store.layoutContent, area: area, side: 98, below: 202, rule: store.smallRule)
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
      ToolColumn(store: store, crop: true).offset(x: -(Layout.column + Layout.gap))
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

// MARK: - B: no container; tools left, actions mirrored on the right; the screen dims behind

struct EditorB: View {
  @Bindable var store: Store
  let area: CGSize

  var body: some View {
    let l = Layout(content: store.layoutContent, area: area, side: 84, below: 186, rule: store.smallRule)
    HStack(alignment: .top, spacing: Layout.gap) {
      ToolColumn(store: store)
      VStack(spacing: 12) {
        ShotView(store: store, size: l.shot)
          .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
        CommentField(shot: store.shot, width: l.pane - 20)
          .padding(.horizontal, 10).padding(.vertical, 8)
          .glassEffect(in: RoundedRectangle(cornerRadius: 16))
        HStack(spacing: 8) {
          if store.saved {
            SlotLabel(store: store)
          } else {
            Text("Saves to").foregroundStyle(.secondary)
            Text(store.names[store.destination]).fontWeight(.semibold)
          }
          UndoRecaptureChip(store: store)
        }
        .font(.callout)
        .padding(.horizontal, 12).padding(.vertical, 4)
        .glassEffect(in: Capsule())
      }
      .frame(width: l.pane)
      ActionColumn(store: store)
    }
  }
}

struct ActionColumn: View {
  @Bindable var store: Store

  var body: some View {
    VStack(spacing: 8) {
      VStack(spacing: 6) {
        if store.cropping {
          IconButton(symbol: "checkmark", help: "Apply crop", prominent: true) { store.applyCrop() }
          IconButton(symbol: "arrow.counterclockwise", help: "Reset crop") { store.resetCrop() }
          IconButton(symbol: "xmark", help: "Cancel crop") { store.cancelCrop() }
        } else {
          IconButton(symbol: "checkmark", help: store.saved ? "Done (⌘↩)" : "Save to \(store.names[store.destination]) (⌘↩)",
                     prominent: true) { store.done() }
          IconButton(symbol: "doc.on.doc", help: "Copy image + Comment") { store.copy() }
          IconButton(symbol: "crop", help: "Crop") { store.toggleCrop() }
          if store.saved {
            if store.showUndoRecapture {
              IconButton(symbol: "arrow.uturn.backward", help: "Undo Re-capture") { store.undoRecapture() }
            }
            IconButton(symbol: "camera.viewfinder", help: "Re-capture") { store.recapture() }
          } else {
            IconButton(symbol: "trash", help: "Discard (⌘⌫)", role: .destructive) { store.discard() }
          }
        }
      }
      .buttonBorderShape(.circle)
      if !store.saved && !store.cropping {
        VStack(spacing: 2) {
          ForEach(0..<5, id: \.self) { i in
            let on = store.destination == i
            Button { store.destination = i } label: {
              Text("\(i + 1)").font(.system(size: 13, weight: .semibold).monospacedDigit())
                .frame(width: 30, height: 26)
                .foregroundStyle(on ? .primary : .secondary)
                .background { if on { Capsule().fill(.quaternary) } }
                .overlay(alignment: .trailing) {
                  if store.current == i { Circle().fill(.tint).frame(width: 4, height: 4).offset(x: -1) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("\(store.names[i]) (⌘\(i + 1))")
          }
        }
        .padding(.vertical, 6)
        .frame(width: Layout.column)
        .glassEffect(in: RoundedRectangle(cornerRadius: 23))
      }
    }
    .frame(width: Layout.column)
  }
}

// MARK: - C: a header bar above the Shot holds every control, like a sheet's Cancel / Done

struct EditorC: View {
  @Bindable var store: Store
  let area: CGSize

  var body: some View {
    let l = Layout(content: store.layoutContent, area: area, side: 84, above: 50, below: 162, rule: store.smallRule)
    VStack(spacing: 12) {
      Group {
        if store.cropping {
          HStack(spacing: 8) {
            Text("Crop").font(.headline).padding(.leading, 8)
            Spacer()
            CropBar(store: store)
          }
        } else {
          ViewThatFits(in: .horizontal) {
            header(names: true)
            header(names: false)
          }
        }
      }
      .padding(4)
      .frame(width: l.pane)
      .glassEffect(in: Capsule())
      ShotView(store: store, size: l.shot)
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        .overlay(alignment: .topLeading) {
          ToolColumn(store: store).offset(x: -(Layout.column + Layout.gap))
        }
      CommentField(shot: store.shot, width: l.pane - 20)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(width: l.pane)
        .glassEffect(in: RoundedRectangle(cornerRadius: 16))
    }
  }

  func header(names: Bool) -> some View {
    HStack(spacing: 8) {
      if store.saved {
        IconButton(symbol: "camera.viewfinder", help: "Re-capture") { store.recapture() }.buttonBorderShape(.circle)
      } else {
        IconButton(symbol: "xmark", help: "Discard (⌘⌫)", role: .destructive) { store.discard() }.buttonBorderShape(.circle)
      }
      IconButton(symbol: "crop", help: "Crop") { store.toggleCrop() }.buttonBorderShape(.circle)
      Spacer(minLength: 6)
      if store.saved { SlotLabel(store: store) } else { SlotChips(store: store, names: names) }
      Spacer(minLength: 6)
      UndoRecaptureChip(store: store)
      IconButton(symbol: "doc.on.doc", help: "Copy image + Comment") { store.copy() }.buttonBorderShape(.circle)
      DoneButton(store: store)
    }
    .fixedSize(horizontal: true, vertical: false)
    .frame(minWidth: 0, maxWidth: .infinity)
  }
}

// MARK: - D: the Shot and Comment are one card; controls sit inside the Comment like a chat composer

struct EditorD: View {
  @Bindable var store: Store
  let area: CGSize

  var body: some View {
    let l = Layout(content: store.layoutContent, area: area, side: 84, below: 198, rule: store.smallRule)
    VStack(spacing: 0) {
      ShotView(store: store, size: l.shot, radius: l.shot.width < l.pane ? 8 : 0)
        .frame(width: l.pane, height: l.shot.height)
        .padding(.vertical, l.shot.width < l.pane ? 12 : 0)
        .background(.black.opacity(0.12))
      VStack(alignment: .leading, spacing: 10) {
        CommentField(shot: store.shot, width: l.pane - 24)
        HStack(spacing: 8) {
          if store.cropping {
            Spacer()
            CropBar(store: store)
          } else {
            if store.saved { SlotLabel(store: store) } else { destinationMenu }
            Button { store.toggleCrop() } label: { Image(systemName: "crop") }.buttonStyle(.plain).help("Crop")
            if store.saved {
              Button { store.recapture() } label: { Image(systemName: "camera.viewfinder") }.buttonStyle(.plain).help("Re-capture")
            }
            Spacer(minLength: 8)
            UndoRecaptureChip(store: store)
            if !store.saved {
              Button(role: .destructive) { store.discard() } label: { Image(systemName: "trash") }
                .buttonStyle(.plain).help("Discard (⌘⌫)")
            }
            Button { store.copy() } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.plain).help("Copy image + Comment")
            DoneButton(store: store)
          }
        }
        .foregroundStyle(.secondary)
      }
      .padding(12)
    }
    .frame(width: l.pane)
    .clipShape(RoundedRectangle(cornerRadius: 20))
    .glassEffect(in: RoundedRectangle(cornerRadius: 20))
    .overlay(alignment: .topLeading) {
      ToolColumn(store: store).offset(x: -(Layout.column + Layout.gap))
    }
  }

  var destinationMenu: some View {
    Menu {
      ForEach(0..<5, id: \.self) { i in
        Button("\(i + 1)  \(store.names[i])\(store.current == i ? "  (Current)" : "")") { store.destination = i }
      }
    } label: {
      Label(store.names[store.destination], systemImage: "tray")
    }
    .menuStyle(.button)
    .buttonStyle(.glass)
    .fixedSize()
    .help("Save to… (⌘1–⌘5)")
  }
}
