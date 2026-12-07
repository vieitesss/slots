// PROTOTYPE: throwaway. What Capture shows instead of the crosshair while Screen Recording is missing.
import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor final class MissingPanel {
  static let shared = MissingPanel()
  var panel: GlassPanel?
  var monitors: [Any] = []
  var token = 0
  var isOpen: Bool { panel?.isVisible == true }

  func show() {
    close()
    let v = Store.shared.variant(.panel)
    let p = makePanel(keyable: true)
    p.level = .statusBar
    let size = host(content(v), in: p)
    p.setFrame(frame(v, size), display: true)
    p.alphaValue = 0
    p.makeKeyAndOrderFront(nil)
    NSAnimationContext.runAnimationGroup { $0.duration = 0.15; p.animator().alphaValue = 1 }
    panel = p

    monitors.append(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
      MainActor.assumeIsolated {
        guard MissingPanel.shared.isOpen else { return e }
        if Int(e.keyCode) == kVK_Escape { MissingPanel.shared.close(); return nil }
        if Int(e.keyCode) == kVK_Return { Flow.startGrant(); return nil }
        return e
      }
    }!)
    monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
      MainActor.assumeIsolated { MissingPanel.shared.close() }
    }!)
    if v == .C {
      token += 1
      let t = token
      DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
        if t == self.token, self.panel?.frame.contains(NSEvent.mouseLocation) == false { self.close() }
      }
    }
    Store.shared.note("Capture without permission: panel \(v.rawValue)")
  }

  func close() {
    monitors.forEach { NSEvent.removeMonitor($0) }
    monitors = []
    guard let p = panel else { return }
    panel = nil
    NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; p.animator().alphaValue = 0 }) { p.orderOut(nil) }
  }

  func content(_ v: Variant) -> AnyView {
    switch v {
    case .A: AnyView(MissingHUD())
    case .B: AnyView(MissingHanging())
    case .C: AnyView(MissingToast())
    }
  }

  func frame(_ v: Variant, _ size: CGSize) -> CGRect {
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main!
    let vf = screen.visibleFrame
    switch v {
    case .A:
      return CGRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2 + vf.height * 0.1, width: size.width, height: size.height)
    case .B:
      let icon = AppDelegate.shared.iconFrame
      let x = min(icon.midX - size.width + 34, vf.maxX - size.width - 6)
      return CGRect(x: x, y: icon.minY - size.height - 2, width: size.width, height: size.height)
    case .C:
      let x = min(max(mouse.x + 8, vf.minX), vf.maxX - size.width)
      let y = min(max(mouse.y - size.height - 8, vf.minY), vf.maxY - size.height)
      return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
  }
}

// MARK: - A: Centre HUD, where the crosshair would have appeared

struct MissingHUD: View {
  var body: some View {
    VStack(spacing: 14) {
      ZStack {
        Circle().fill(.orange.opacity(0.18)).frame(width: 58, height: 58)
        Image(systemName: "rectangle.dashed.badge.record").font(.system(size: 26, weight: .medium)).foregroundStyle(.orange)
      }
      VStack(spacing: 5) {
        Text("Slots can't see your screen").font(.title3.weight(.semibold))
        Text("Turn on Screen Recording to capture. Your saved Shots still work.")
          .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
      HStack(spacing: 10) {
        Button { MissingPanel.shared.close() } label: { Text("Not now").frame(maxWidth: .infinity) }
          .buttonStyle(.glass)
        Button { Flow.startGrant() } label: { Text("Allow…").frame(maxWidth: .infinity) }
          .buttonStyle(.glassProminent)
      }
      .controlSize(.large)
      Text("esc  ·  ↩").font(.caption2).foregroundStyle(.tertiary)
    }
    .frame(width: 300)
    .padding(22)
    .glassEffect(in: RoundedRectangle(cornerRadius: 28))
    .padding(24)
  }
}

// MARK: - B: Hangs from the Menu bar icon, next to its warning mark

struct MissingHanging: View {
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Spacer()
        Triangle().fill(.clear).frame(width: 18, height: 9).glassEffect(in: Triangle()).padding(.trailing, 25)
      }
      VStack(alignment: .leading, spacing: 10) {
        Label {
          VStack(alignment: .leading, spacing: 2) {
            Text("Screen Recording is off").font(.headline)
            Text("Capture needs it. Browsing and copying Shots don't.").font(.caption).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        } icon: {
          Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
        HStack {
          Spacer()
          Button("Not now") { MissingPanel.shared.close() }.buttonStyle(.glass)
          Button("Allow…") { Flow.startGrant() }.buttonStyle(.glassProminent)
        }
      }
      .frame(width: 270)
      .padding(14)
      .glassEffect(in: RoundedRectangle(cornerRadius: 20))
    }
    .padding(.horizontal, 10)
    .padding(.bottom, 16)
  }
}

// MARK: - C: Toast at the cursor, where the capture would start

struct MissingToast: View {
  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
      Text("Screen Recording is off").font(.callout.weight(.medium))
      Button("Allow…") { Flow.startGrant() }.buttonStyle(.glassProminent).controlSize(.small)
    }
    .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 6)
    .glassEffect(in: Capsule())
    .padding(10)
    .fixedSize()
  }
}
