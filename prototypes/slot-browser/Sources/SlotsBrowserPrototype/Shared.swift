// PROTOTYPE: throwaway. Pieces every browser variant uses: the editor stub, hiding the browser, menus, drops, toasts.
import AppKit
import SwiftUI

/// Hides whatever browser windows are on screen while the editor or a capture is running, then brings them back.
@MainActor enum Browser {
  static let id = NSUserInterfaceItemIdentifier("browser")
  static var hidden: [NSWindow] = []
  static var suspended = false

  static func hide() {
    suspended = true
    hidden = NSApp.windows.filter { $0.isVisible && $0.identifier == id }
    hidden.forEach { $0.orderOut(nil) }
  }

  static func restore() {
    suspended = false
    hidden.forEach { $0.makeKeyAndOrderFront(nil) }
    hidden = []
  }
}

@MainActor enum Flow {
  static func capture() {
    let wasHidden = Browser.suspended
    if !wasHidden { Browser.hide() }
    CaptureSession.start { shot in
      if let shot { Store.shared.file(shot) } else { Store.shared.note("Capture cancelled") }
      if !wasHidden { Browser.restore() }
    }
  }

  static func open(_ shot: Shot) { EditorController.shared.open(shot) }
}

@MainActor enum Drop {
  /// Dropping onto a Shot: put the dragged Shot before it (reorder or move).
  static func onShot(_ target: Shot) -> Bool {
    let store = Store.shared
    guard let d = store.dragging, let slot = store.slotIndex(of: target) else { return false }
    store.move(d, to: slot, before: target)
    store.dragging = nil
    return true
  }

  /// Dropping onto a Slot: append the dragged Shot to it.
  static func onSlot(_ i: Int) -> Bool {
    let store = Store.shared
    guard let d = store.dragging else { return false }
    if store.slotIndex(of: d) == i { return false }
    store.move(d, to: i)
    store.dragging = nil
    return true
  }
}

// MARK: - Editor stub (its layout is another ticket)

@MainActor final class EditorController {
  static let shared = EditorController()
  var panel: KeyPanel?

  func open(_ shot: Shot) {
    Browser.hide()
    panel?.orderOut(nil)
    let screen = NSScreen.main!.visibleFrame
    let p = makePanel(.zero, nonactivating: false)
    p.level = .floating
    let host = NSHostingView(rootView: EditorStub(shot: shot))
    p.contentView = host
    let size = host.fittingSize
    p.setFrame(CGRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height - 40, width: size.width, height: size.height), display: true)
    NSApp.activate()
    p.makeKeyAndOrderFront(nil)
    panel = p
    Store.shared.note("Editor opened; browser hidden")
  }

  func done() {
    panel?.orderOut(nil)
    panel = nil
    Browser.restore()
    Store.shared.note("Editor closed; browser restored")
  }

  func recapture(_ shot: Shot) {
    panel?.orderOut(nil)
    Store.shared.note("Re-capture: editor and browser off screen")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
      CaptureSession.start { new in
        if let new {
          shot.image = new.image; shot.scale = new.scale; shot.screenFrame = new.screenFrame
          Store.shared.note("Re-captured; Comment kept")
        }
        NSApp.activate()
        self.panel?.makeKeyAndOrderFront(nil)
      }
    }
  }
}

struct EditorStub: View {
  @Bindable var shot: Shot
  private var store: Store { .shared }

  var body: some View {
    let fit = fitted(shot.pointSize, in: CGSize(width: 900, height: 520))
    VStack(spacing: 14) {
      Text("Editor stub: its layout is decided in “How should the editor be laid out and sized?”")
        .font(.caption).foregroundStyle(.secondary)
      Image(nsImage: shot.nsImage).resizable().frame(width: fit.width, height: fit.height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .onDrag { Output.dragShot(shot) }
      TextField("Add a comment", text: $shot.comment, axis: .vertical)
        .lineLimit(3...8).textFieldStyle(.plain)
        .frame(width: max(fit.width, 420))
      HStack {
        Button("Re-capture", systemImage: "camera.viewfinder") { EditorController.shared.recapture(shot) }
        Button("Copy", systemImage: "doc.on.doc") { Output.copy(shot) }
        Menu("Move to", systemImage: "arrow.right.square") {
          ForEach(0..<5, id: \.self) { i in
            Button("\(i + 1)  \(store.names[i])") { store.move(shot, to: i) }.disabled(store.slotIndex(of: shot) == i)
          }
        }.fixedSize()
        Button("Delete", systemImage: "trash", role: .destructive) { store.delete(shot); EditorController.shared.done() }
        Spacer()
        Button("Done") { EditorController.shared.done() }.buttonStyle(.glassProminent).keyboardShortcut(.return, modifiers: .command)
      }
      .buttonStyle(.glass)
      .frame(width: max(fit.width, 420))
    }
    .padding(22)
    .glassEffect(in: RoundedRectangle(cornerRadius: 26))
    .padding(20)
    .fixedSize()
  }
}

func fitted(_ size: CGSize, in box: CGSize) -> CGSize {
  let s = min(1, box.width / size.width, box.height / size.height)
  return CGSize(width: (size.width * s).rounded(), height: (size.height * s).rounded())
}

// MARK: - Shared rows and menus

struct ShotMenu: View {
  let shot: Shot
  private var store: Store { .shared }

  var body: some View {
    Button("Open in Editor") { Flow.open(shot) }
    Divider()
    Button("Copy") { Output.copy(shot) }
    Button("Copy Image") { Output.copyImage(shot) }
    Button("Copy Comment") { Output.copyComment(shot) }.disabled(shot.comment.isEmpty)
    Divider()
    Menu("Move to") {
      ForEach(0..<5, id: \.self) { i in
        Button("\(i + 1)  \(store.names[i])") { store.move(shot, to: i) }.disabled(store.slotIndex(of: shot) == i)
      }
    }
    Divider()
    Button("Delete", role: .destructive) { store.delete(shot) }
  }
}

struct SlotMenu: View {
  let index: Int
  private var store: Store { .shared }

  var body: some View {
    let empty = store.slots[index].isEmpty
    Button("Make Current Slot") { store.makeCurrent(index) }.disabled(store.current == index)
    Button("Rename…") { store.renaming = index }
    Divider()
    Button("Copy Slot") { Output.copySlot(index) }.disabled(empty)
    Button("Copy Slot Comments") { Output.copySlotComments(index) }
      .disabled(!store.slots[index].contains { !$0.comment.isEmpty })
    Divider()
    Button("Clear Slot…", role: .destructive) { store.confirmingClear = index }.disabled(empty)
  }
}

/// The Slot's name; double-click (or Rename…) edits it in place.
struct SlotName: View {
  let index: Int
  var font: Font = .headline
  @FocusState private var focused: Bool
  private var store: Store { .shared }

  var body: some View {
    if store.renaming == index {
      TextField("Slot name", text: Bindable(store).renameText)
        .textFieldStyle(.plain).font(font).focused($focused)
        .onAppear { store.renameText = store.names[index]; focused = true }
        .onSubmit { store.rename(index, to: store.renameText) }
        .onExitCommand { store.renaming = nil }
    } else {
      Text(store.names[index]).font(font).lineLimit(1)
        .onTapGesture(count: 2) { store.renaming = index }
    }
  }
}

struct CurrentBadge: View {
  var compact = false
  var body: some View {
    Label(compact ? "" : "Current", systemImage: "smallcircle.filled.circle")
      .labelStyle(compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
      .font(.caption.weight(.semibold)).foregroundStyle(.tint)
      .help("Current Slot: new captures go here")
  }
}

struct AnyLabelStyle: LabelStyle {
  let make: (Configuration) -> AnyView
  init<S: LabelStyle>(_ s: S) { make = { AnyView(s.makeBody(configuration: $0)) } }
  func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

/// Thumbnail that drags out as the copied file, reorders/moves on drop, and has the Shot menu.
struct ShotThumb: View {
  let shot: Shot
  var size: CGSize
  var fill = true
  var selected = false
  var onTap: () -> Void = {}
  var onDoubleTap: (() -> Void)?
  private var targeted: Bool { Store.shared.dropTarget == "shot-\(shot.id)" }

  var body: some View {
    Image(nsImage: shot.nsImage)
      .resizable()
      .aspectRatio(contentMode: fill ? .fill : .fit)
      .frame(width: size.width, height: size.height)
      .clipShape(RoundedRectangle(cornerRadius: 9))
      .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? Color.accentColor : .primary.opacity(0.12), lineWidth: selected ? 3 : 1))
      .overlay(alignment: .leading) {
        if targeted { Capsule().fill(Color.accentColor).frame(width: 4).padding(.vertical, 4).offset(x: -6) }
      }
      .contentShape(Rectangle())
      .onDrag { Output.dragShot(shot) }
      .onDrop(of: [.fileURL], isTargeted: Store.shared.target("shot-\(shot.id)")) { _ in Drop.onShot(shot) }
      .gesture(TapGesture(count: 2).onEnded { (onDoubleTap ?? { Flow.open(shot) })() }.exclusively(before: TapGesture().onEnded { onTap() }))
      .contextMenu { ShotMenu(shot: shot) }
      .help(shot.comment.isEmpty ? "No Comment" : shot.comment)
  }
}

/// Bottom-of-panel strip: Clear Slot confirmation, then delete-undo, then the last action.
struct StatusStrip: View {
  private var store: Store { .shared }

  var body: some View {
    Group {
      if let i = store.confirmingClear {
        HStack {
          Text("Clear “\(store.names[i])”? \(store.slots[i].count) Shots will be deleted.").font(.callout)
          Spacer()
          Button("Cancel") { store.confirmingClear = nil }.keyboardShortcut(.cancelAction)
          Button("Clear", role: .destructive) { store.clear(i) }.buttonStyle(.glassProminent).tint(.red)
        }
      } else if store.lastDeleted != nil {
        HStack {
          Text("Shot deleted").font(.callout)
          Spacer()
          Button("Undo") { store.undoDelete() }.keyboardShortcut("z", modifiers: .command)
        }
      }
    }
    .buttonStyle(.glass)
    .animation(.snappy, value: store.confirmingClear)
  }
}
