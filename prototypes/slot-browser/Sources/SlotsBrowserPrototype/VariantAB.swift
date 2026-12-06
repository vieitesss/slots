// PROTOTYPE: throwaway. Variant A (menu bar panel) and variant B (edge shelf).
import AppKit
import SwiftUI

/// Closes a transient panel when the user clicks in another app.
@MainActor final class OutsideClick {
  var monitor: Any?
  func start(_ onClick: @escaping () -> Void) {
    stop()
    monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
      MainActor.assumeIsolated { if !Browser.suspended { onClick() } }
    }
  }
  func stop() { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil }
}

// MARK: - A: menu bar panel

@MainActor final class MenuBarPanel {
  static let shared = MenuBarPanel()
  var panel: KeyPanel?
  let outside = OutsideClick()

  func toggle() { panel?.isVisible == true ? close() : show() }

  func show() {
    let size = CGSize(width: 452, height: 580)
    let p = panel ?? {
      let p = makePanel(CGRect(origin: .zero, size: size))
      p.identifier = Browser.id
      p.level = .statusBar
      p.contentView = NSHostingView(rootView: MenuBarPanelView())
      panel = p
      return p
    }()
    let icon = AppDelegate.shared.iconButton.window!.frame
    let screen = NSScreen.screens.first { $0.frame.contains(icon.origin) } ?? NSScreen.main!
    let x = min(max(icon.midX - size.width / 2, screen.visibleFrame.minX + 8), screen.visibleFrame.maxX - size.width - 8)
    p.setFrame(CGRect(x: x, y: icon.minY - size.height - 4, width: size.width, height: size.height), display: true)
    Store.shared.view(Store.shared.viewing)
    p.makeKeyAndOrderFront(nil)
    outside.start { [weak self] in self?.close() }
  }

  func close() { panel?.orderOut(nil); outside.stop() }
}

struct MenuBarPanelView: View {
  private var store: Store { .shared }
  private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

  var body: some View {
    let i = store.viewing
    VStack(spacing: 12) {
      GlassEffectContainer(spacing: 8) {
        HStack(spacing: 8) {
          ForEach(0..<5, id: \.self) { SlotTab(index: $0) }
        }
      }

      HStack(spacing: 8) {
        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
          .help("Drag to drop the whole Slot into another app")
          .onDrag { Output.dragSlot(i) }
        SlotName(index: i, font: .title3.weight(.semibold))
        if store.current == i {
          CurrentBadge()
        } else {
          Button("Make Current") { store.makeCurrent(i) }.buttonStyle(.glass).controlSize(.small)
        }
        Spacer()
        Menu { SlotMenu(index: i) } label: { Image(systemName: "ellipsis") }
          .menuStyle(.button).buttonStyle(.glass).menuIndicator(.hidden).fixedSize()
      }

      ScrollView {
        if store.slots[i].isEmpty {
          ContentUnavailableView("Empty Slot", systemImage: "square.dashed",
                                 description: Text(store.current == i ? "New captures land here." : "Drop Shots on its tab to move them here."))
            .frame(height: 300)
        } else {
          LazyVGrid(columns: columns, spacing: 14) {
            ForEach(store.slots[i]) { shot in
              VStack(alignment: .leading, spacing: 5) {
                ShotThumb(shot: shot, size: CGSize(width: 196, height: 122), selected: store.selected === shot,
                          onTap: { Flow.open(shot) })
                Text(shot.comment.isEmpty ? "No Comment" : shot.comment)
                  .font(.caption).lineLimit(2).foregroundStyle(shot.comment.isEmpty ? .tertiary : .secondary)
                  .frame(height: 30, alignment: .topLeading)
              }
            }
          }
          .padding(.vertical, 2)
        }
      }
      .scrollIndicators(.never)

      StatusStrip()

      HStack {
        Button("Capture", systemImage: "camera.viewfinder") { MenuBarPanel.shared.close(); Flow.capture() }
        Spacer()
        Button("Copy Comments") { Output.copySlotComments(i) }
          .disabled(!store.slots[i].contains { !$0.comment.isEmpty })
        Button("Copy Slot", systemImage: "doc.on.doc") { Output.copySlot(i) }
          .buttonStyle(.glassProminent).disabled(store.slots[i].isEmpty)
      }
      .buttonStyle(.glass)
    }
    .padding(16)
    .glassEffect(in: RoundedRectangle(cornerRadius: 26))
    .padding(4)
    .onExitCommand { MenuBarPanel.shared.close() }
  }
}

/// One of the five Slot tabs: number, Shot count, Current dot. Drop a Shot on it to move it there.
struct SlotTab: View {
  let index: Int
  private var targeted: Bool { Store.shared.dropTarget == "slot-\(index)" }
  private var store: Store { .shared }

  var body: some View {
    Button { store.view(index) } label: {
      VStack(spacing: 1) {
        Text("\(index + 1)").font(.title3.weight(.bold))
        Text(store.slots[index].isEmpty ? "–" : "\(store.slots[index].count)").font(.caption2).foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, minHeight: 40)
      .overlay(alignment: .topTrailing) {
        if store.current == index { Circle().fill(.tint).frame(width: 7, height: 7).padding(5) }
      }
    }
    .buttonStyle(store.viewing == index ? AnyPrimitiveButtonStyle(.glassProminent) : AnyPrimitiveButtonStyle(.glass))
    .scaleEffect(targeted ? 1.1 : 1)
    .animation(.snappy, value: targeted)
    .onDrop(of: [.fileURL], isTargeted: Store.shared.target("slot-\(index)")) { _ in Drop.onSlot(index) }
    .contextMenu { SlotMenu(index: index) }
    .help(store.names[index] + (store.current == index ? " · Current Slot" : ""))
  }
}

// MARK: - B: edge shelf

@MainActor final class Shelf {
  static let shared = Shelf()
  var panel: KeyPanel?
  let width: CGFloat = 372

  func toggle() { panel?.isVisible == true ? close() : show() }

  func frame(open: Bool) -> CGRect {
    let vf = NSScreen.main!.visibleFrame
    return CGRect(x: open ? vf.maxX - width : vf.maxX + 4, y: vf.minY + 8, width: width, height: vf.height - 16)
  }

  func show() {
    let p = panel ?? {
      let p = makePanel(frame(open: false))
      p.identifier = Browser.id
      p.level = .floating
      p.contentView = NSHostingView(rootView: ShelfView())
      panel = p
      return p
    }()
    p.setFrame(frame(open: false), display: false)
    p.orderFrontRegardless()
    p.makeKey()
    NSAnimationContext.runAnimationGroup { ctx in
      ctx.duration = 0.22
      ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
      p.animator().setFrame(frame(open: true), display: true)
    }
  }

  func close() {
    guard let p = panel, p.isVisible else { return }
    NSAnimationContext.runAnimationGroup({ ctx in
      ctx.duration = 0.18
      p.animator().setFrame(frame(open: false), display: true)
    }, completionHandler: { p.orderOut(nil) })
  }
}

struct ShelfView: View {
  private var store: Store { .shared }

  var body: some View {
    VStack(spacing: 10) {
      HStack {
        Text("Slots").font(.title2.weight(.bold))
        Spacer()
        Button("Capture", systemImage: "camera.viewfinder") { Flow.capture() }.labelStyle(.iconOnly)
        Button("Close", systemImage: "xmark") { Shelf.shared.close() }.labelStyle(.iconOnly)
      }
      .buttonStyle(.glass)

      ScrollView {
        VStack(spacing: 8) {
          ForEach(0..<5, id: \.self) { ShelfSection(index: $0) }
        }
      }
      .scrollIndicators(.never)

      StatusStrip()
    }
    .padding(14)
    .glassEffect(in: RoundedRectangle(cornerRadius: 26))
    .padding(.leading, 4)
    .padding(.trailing, 8)
    .onExitCommand { Shelf.shared.close() }
  }
}

struct ShelfSection: View {
  let index: Int
  private var targeted: Bool { Store.shared.dropTarget == "slot-\(index)" }
  private var store: Store { .shared }

  var body: some View {
    let shots = store.slots[index]
    let isCurrent = store.current == index
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Button { store.makeCurrent(index) } label: {
          Text("\(index + 1)").font(.callout.weight(.bold).monospacedDigit())
            .frame(width: 24, height: 24)
            .background(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: Circle())
            .foregroundStyle(isCurrent ? .white : .primary)
        }
        .buttonStyle(.plain).help(isCurrent ? "Current Slot" : "Make Current Slot")
        SlotName(index: index)
        if isCurrent { CurrentBadge(compact: true) }
        Spacer()
        Text(shots.isEmpty ? "Empty" : "\(shots.count)").font(.caption).foregroundStyle(.secondary)
        Menu { SlotMenu(index: index) } label: { Image(systemName: "ellipsis.circle") }
          .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
      }
      .contentShape(Rectangle())
      .onDrag { Output.dragSlot(index) }

      if shots.isEmpty {
        RoundedRectangle(cornerRadius: 10).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
          .foregroundStyle(.tertiary)
          .frame(height: 54)
          .overlay(Text(isCurrent ? "Captures land here" : "Drop Shots here").font(.caption).foregroundStyle(.tertiary))
      } else {
        ScrollView(.horizontal) {
          HStack(spacing: 8) {
            ForEach(shots) { shot in
              let h: CGFloat = 92
              ShotThumb(shot: shot, size: CGSize(width: min(max(h * shot.aspect, 64), 190), height: h),
                        selected: store.selected === shot, onTap: { Flow.open(shot) })
                .overlay(alignment: .bottomLeading) {
                  if !shot.comment.isEmpty {
                    Image(systemName: "text.bubble.fill").font(.caption2).padding(4)
                      .foregroundStyle(.white).shadow(radius: 2)
                  }
                }
            }
          }
          .padding(.horizontal, 6).padding(.vertical, 2)
        }
        .scrollIndicators(.never)
      }
    }
    .padding(10)
    .background(RoundedRectangle(cornerRadius: 16).fill(targeted ? Color.accentColor.opacity(0.18) : isCurrent ? Color.accentColor.opacity(0.07) : .clear))
    .onDrop(of: [.fileURL], isTargeted: Store.shared.target("slot-\(index)")) { _ in Drop.onSlot(index) }
  }
}
