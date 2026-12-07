// PROTOTYPE: throwaway. The first-launch welcome window, its three variants, the Hotkey recorder, and the collapse into the icon.
import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor final class Welcome {
  static let shared = Welcome()
  var panel: GlassPanel?
  var isOpen: Bool { panel?.isVisible == true }

  func show() {
    panel?.orderOut(nil)
    Store.shared.welcomeStep = Store.shared.firstStep
    let p = makePanel(keyable: true, nonactivating: false)
    p.level = .normal
    p.isMovableByWindowBackground = true
    let size = host(content(), in: p)
    p.setFrame(frame(for: size), display: true)
    NSApp.activate(ignoringOtherApps: true)
    p.makeKeyAndOrderFront(nil)
    p.orderFrontRegardless()
    panel = p
    Store.shared.note("Welcome \(Store.shared.variant(.welcome).rawValue) opened")
  }

  /// Brings the Welcome window back in front, after System Settings had it.
  func front() {
    guard let p = panel, p.isVisible else { return }
    NSApp.activate(ignoringOtherApps: true)
    p.makeKeyAndOrderFront(nil)
    p.orderFrontRegardless()
  }

  func content() -> AnyView {
    switch Store.shared.variant(.welcome) {
    case .A: AnyView(WelcomeFormCard())
    case .B: AnyView(WelcomeHeroSteps())
    case .C: AnyView(WelcomeHanging())
    }
  }

  func frame(for size: CGSize) -> CGRect {
    let screen = NSScreen.main!
    if Store.shared.variant(.welcome) == .C {
      let icon = AppDelegate.shared.iconFrame
      let x = min(icon.midX - size.width + 34, screen.visibleFrame.maxX - size.width - 6)
      return CGRect(x: x, y: icon.minY - size.height - 2, width: size.width, height: size.height)
    }
    let vf = screen.visibleFrame
    return CGRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2 + vf.height * 0.08, width: size.width, height: size.height)
  }

  /// Done: the window shrinks and flies into the Menu bar icon so the user sees where Slots lives.
  func done() {
    guard let p = panel else { return }
    let from = p.frame
    let screen = p.screen ?? NSScreen.main!
    let icon = AppDelegate.shared.iconFrame
    let overlay = makePanel(keyable: false)
    overlay.level = .statusBar
    overlay.ignoresMouseEvents = true
    overlay.setFrame(screen.frame, display: false)
    let local = CGRect(x: from.minX - screen.frame.minX, y: screen.frame.maxY - from.maxY, width: from.width, height: from.height)
    let target = CGPoint(x: icon.midX - screen.frame.minX, y: screen.frame.maxY - icon.midY)
    let model = CollapseModel()
    overlay.contentView = NSHostingView(rootView: CollapseOverlay(content: content(), from: local, to: target, model: model))
    overlay.orderFrontRegardless()
    p.orderOut(nil)
    panel = nil
    DispatchQueue.main.async {
      withAnimation(.timingCurve(0.5, 0, 0.85, 0.4, duration: 0.5)) { model.collapsed = true }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
      overlay.orderOut(nil)
      AppDelegate.shared.pulseIcon()
      Store.shared.note("Welcome done: collapsed into the Menu bar icon")
    }
  }
}

@Observable final class CollapseModel { var collapsed = false }

struct CollapseOverlay: View {
  let content: AnyView
  let from: CGRect
  let to: CGPoint
  let model: CollapseModel

  var body: some View {
    let c = model.collapsed
    content
      .frame(width: from.width, height: from.height)
      .scaleEffect(c ? 0.03 : 1)
      .opacity(c ? 0 : 1)
      .position(c ? to : CGPoint(x: from.midX, y: from.midY))
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .allowsHitTesting(false)
  }
}

let pitch = "Capture your screen, mark it up, and paste it into any agent chat."
let askAgain = "macOS will sometimes ask again. Choose Allow."
let axWhy = "Optional. Lets Slots bring System Settings to the middle of your screen."

// MARK: - Steps (shared by every variant)

/// The Welcome window walks through these in order. Done is on the last one.
enum WelcomeStep: Int, CaseIterable {
  case permissions, shortcuts, login

  var title: String {
    switch self {
    case .permissions: "Permissions"
    case .shortcuts: "Shortcuts"
    case .login: "Open at login"
    }
  }

  var heading: String {
    switch self {
    case .permissions: "Let Slots see your screen"
    case .shortcuts: "Pick your shortcuts"
    case .login: "Start Slots with your Mac"
    }
  }
}

@MainActor enum WelcomeNav {
  static var step: WelcomeStep { WelcomeStep(rawValue: Store.shared.welcomeStep) ?? .permissions }

  static func go(_ delta: Int) {
    let store = Store.shared
    let next = min(max(store.welcomeStep + delta, 0), WelcomeStep.allCases.count - 1)
    guard next != store.welcomeStep else { return }
    RecorderState.shared.stop()
    store.welcomeForward = delta > 0
    withAnimation(.spring(duration: 0.4, bounce: 0.1)) { store.welcomeStep = next }
    store.note("Welcome step \(next + 1): \(step.title)")
  }

  /// Continue waits only on the shortcuts step, for a Capture binding that registered.
  static var canContinue: Bool { step != .shortcuts || Store.shared.captureWorks }
}

/// The current step's content, sliding left or right as the user moves through the steps.
struct StepContent: View {
  enum Look { case card, pane, hanging }
  let look: Look
  private var store: Store { .shared }

  var body: some View {
    let forward = store.welcomeForward
    ZStack(alignment: .topLeading) {
      Group {
        switch WelcomeNav.step {
        case .permissions: PermissionsStep(look: look)
        case .shortcuts: ShortcutsStep(look: look)
        case .login: LoginStep(look: look)
        }
      }
      .id(store.welcomeStep)
      .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                              removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .clipped()
  }
}

struct PermissionsStep: View {
  let look: StepContent.Look
  private var store: Store { .shared }

  var body: some View {
    VStack(alignment: .leading, spacing: look == .hanging ? 12 : 16) {
      if look == .hanging {
        VStack(alignment: .leading, spacing: 5) {
          PermissionControl(permission: .accessibility, style: .banner)
          Text(axWhy).font(.caption2).foregroundStyle(.secondary).padding(.leading, 4).fixedSize(horizontal: false, vertical: true)
        }
        VStack(alignment: .leading, spacing: 5) {
          PermissionControl(permission: .screenRecording, style: .banner)
          Text(askAgain).font(.caption2).foregroundStyle(.secondary).padding(.leading, 4)
        }
      } else {
        PermissionRow(permission: .accessibility, caption: axWhy)
        PermissionRow(permission: .screenRecording, caption: askAgain)
      }
      if !store.granted {
        Text("You can turn Screen Recording on later from the Menu bar icon.")
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

struct PermissionRow: View {
  let permission: Permission
  let caption: String

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Label(permission.title, systemImage: permission.symbol)
        Spacer()
        PermissionControl(permission: permission, style: .compact)
      }
      Text(caption).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    .padding(12)
    .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
  }
}

struct ShortcutsStep: View {
  let look: StepContent.Look
  private var store: Store { .shared }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if look == .hanging {
        HStack(spacing: 10) {
          KeycapTile(id: .capture, title: "Capture")
          KeycapTile(id: .palette, title: "Open palette")
        }
      } else {
        VStack(spacing: 10) {
          HotkeyRow(id: .capture, title: "Capture", style: .pill)
          Divider()
          HotkeyRow(id: .palette, title: "Open palette", style: .pill)
        }
        .padding(12)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
      }
      Text(store.captureWorks ? "Click a shortcut to change it." : "Pick a free Capture shortcut to continue.")
        .font(.caption).foregroundStyle(store.captureWorks ? Color.secondary : Color.orange)
    }
  }
}

struct LoginStep: View {
  let look: StepContent.Look
  private var store: Store { .shared }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("Open at login", systemImage: "power")
        Spacer()
        Toggle("Open at login", isOn: Binding(get: { store.openAtLogin }, set: { store.openAtLogin = $0 }))
          .toggleStyle(.switch).labelsHidden()
      }
        .padding(12)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
      Text("Slots lives in the menu bar. Done tucks this window into its icon.")
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// Back, then Continue, or Done on the last step. ↩ presses the primary button.
struct StepButtons: View {
  var fill = false
  private var store: Store { .shared }

  var body: some View {
    HStack(spacing: 8) {
      if store.welcomeStep > 0 {
        Button("Back") { WelcomeNav.go(-1) }.buttonStyle(.glass)
      }
      if fill { Spacer(minLength: 0) }
      if WelcomeNav.step == .login {
        DoneButton()
      } else {
        Button { WelcomeNav.go(1) } label: { Text("Continue").frame(minWidth: 70) }
          .buttonStyle(.glassProminent)
          .keyboardShortcut(.defaultAction)
          .disabled(!WelcomeNav.canContinue)
      }
    }
    .controlSize(.large)
  }
}

struct PageDots: View {
  private var store: Store { .shared }

  var body: some View {
    HStack(spacing: 6) {
      ForEach(WelcomeStep.allCases, id: \.self) { s in
        Capsule()
          .fill(s.rawValue == store.welcomeStep ? Color.accentColor : Color.primary.opacity(0.2))
          .frame(width: s.rawValue == store.welcomeStep ? 18 : 7, height: 7)
      }
    }
    .animation(.spring(duration: 0.3), value: store.welcomeStep)
  }
}

// MARK: - A: Paged card

struct WelcomeFormCard: View {
  private var store: Store { .shared }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 14) {
        PlaceholderAppIcon(size: 52)
        VStack(alignment: .leading, spacing: 3) {
          Text(store.welcomeStep == 0 ? "Welcome to Slots" : WelcomeNav.step.heading).font(.title2.weight(.semibold))
          Text(store.welcomeStep == 0 ? pitch : "Step \(store.welcomeStep + 1) of \(WelcomeStep.allCases.count)")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
      .animation(.easeOut(duration: 0.2), value: store.welcomeStep)

      StepContent(look: .card)

      HStack {
        PageDots()
        Spacer()
        StepButtons()
      }
    }
    .frame(width: 400, height: 300)
    .padding(22)
    .glassEffect(in: RoundedRectangle(cornerRadius: 28))
    .padding(24)
  }
}

// MARK: - B: Sidebar steps

struct WelcomeHeroSteps: View {
  private var store: Store { .shared }

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      VStack(alignment: .leading, spacing: 12) {
        PlaceholderAppIcon(size: 64)
        Text("Slots").font(.largeTitle.weight(.bold))
        Text(pitch).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 16)
        VStack(alignment: .leading, spacing: 12) {
          ForEach(WelcomeStep.allCases, id: \.self) { s in
            StepMarker(step: s)
          }
        }
      }
      .frame(width: 180, alignment: .leading)
      .padding(24)

      VStack(alignment: .leading, spacing: 16) {
        Text(WelcomeNav.step.heading).font(.title3.weight(.semibold))
          .animation(.easeOut(duration: 0.2), value: store.welcomeStep)
        StepContent(look: .pane)
        StepButtons(fill: true)
      }
      .frame(width: 340, alignment: .leading)
      .padding(24)
      .background(.primary.opacity(0.04))
    }
    .frame(height: 360)
    .glassEffect(in: RoundedRectangle(cornerRadius: 30))
    .clipShape(RoundedRectangle(cornerRadius: 30))
    .padding(24)
  }
}

/// A step in the sidebar: a check once passed, the number otherwise, highlighted when current.
struct StepMarker: View {
  let step: WelcomeStep
  private var store: Store { .shared }

  var body: some View {
    let current = step.rawValue == store.welcomeStep
    let passed = step.rawValue < store.welcomeStep
    HStack(spacing: 10) {
      ZStack {
        Circle().fill(passed ? Color.green : current ? Color.accentColor : Color.primary.opacity(0.12)).frame(width: 22, height: 22)
        if passed { Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(.white) }
        else { Text("\(step.rawValue + 1)").font(.caption.weight(.semibold)).foregroundStyle(current ? .white : .primary) }
      }
      Text(step.title).font(.callout.weight(current ? .semibold : .regular)).foregroundStyle(current ? .primary : .secondary)
    }
    .animation(.spring(duration: 0.3), value: store.welcomeStep)
  }
}

// MARK: - C: Hangs from the Menu bar icon

struct WelcomeHanging: View {
  private var store: Store { .shared }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Spacer()
        Triangle().fill(.clear).frame(width: 18, height: 9).glassEffect(in: Triangle()).padding(.trailing, 25)
      }
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 10) {
          PlaceholderAppIcon(size: 34)
          VStack(alignment: .leading, spacing: 1) {
            Text("Slots lives here").font(.headline)
            Text(pitch).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }
        }
        HStack(spacing: 4) {
          ForEach(WelcomeStep.allCases, id: \.self) { s in
            Capsule().fill(s.rawValue <= store.welcomeStep ? Color.accentColor : Color.primary.opacity(0.15)).frame(height: 4)
          }
        }
        .animation(.spring(duration: 0.3), value: store.welcomeStep)
        Text(WelcomeNav.step.heading).font(.callout.weight(.semibold))
        StepContent(look: .hanging)
        StepButtons(fill: true)
      }
      .frame(width: 290, height: 300)
      .padding(16)
      .glassEffect(in: RoundedRectangle(cornerRadius: 24))
    }
    .padding(.horizontal, 10)
    .padding(.bottom, 16)
  }
}

struct Triangle: Shape {
  func path(in r: CGRect) -> Path {
    Path { p in
      p.move(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.midX, y: r.minY))
      p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.closeSubpath()
    }
  }
}

struct KeycapTile: View {
  let id: HotkeyID
  let title: String

  var body: some View {
    VStack(spacing: 5) {
      Recorder(id: id, style: .keycap)
      Text(title).font(.caption).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity)
  }
}

// MARK: - Shared rows

struct DoneButton: View {
  private var store: Store { .shared }

  var body: some View {
    Button { Welcome.shared.done() } label: { Text("Done").frame(minWidth: 70) }
      .buttonStyle(.glassProminent)
      .keyboardShortcut(.defaultAction)
      .disabled(!store.captureWorks)
  }
}

struct PermissionControl: View {
  enum Style { case compact, banner }
  let permission: Permission
  let style: Style
  private var store: Store { .shared }

  var body: some View {
    let p = permission
    Group {
      if store.isOn(p) {
        Label(style == .banner ? "\(p.title) is on" : "On", systemImage: "checkmark.circle.fill")
          .foregroundStyle(.green)
          .font(style == .banner ? .callout.weight(.medium) : .callout)
          .frame(maxWidth: style == .compact ? nil : .infinity, alignment: style == .banner ? .center : .leading)
          .padding(.vertical, style == .banner ? 8 : 0)
      } else {
        switch style {
        case .compact:
          HStack(spacing: 8) {
            Text("Off").foregroundStyle(.secondary)
            Button("Allow…") { Flow.startGrant(p) }.buttonStyle(.glass)
          }
        case .banner:
          // Screen Recording is the one Capture needs, so only its banner is orange.
          if p == .screenRecording {
            Button { Flow.startGrant(p) } label: {
              Label("Allow \(p.title)", systemImage: p.symbol).frame(maxWidth: .infinity)
            }.buttonStyle(.glassProminent).controlSize(.large).tint(.orange)
          } else {
            Button { Flow.startGrant(p) } label: {
              Label("Allow \(p.title)", systemImage: p.symbol).frame(maxWidth: .infinity)
            }.buttonStyle(.glass).controlSize(.large)
          }
        }
      }
    }
    .animation(.spring(duration: 0.35), value: store.isOn(p))
  }
}

struct HotkeyRow: View {
  let id: HotkeyID
  let title: String
  let style: Recorder.Style
  private var store: Store { .shared }

  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      Text(title)
      Spacer()
      Recorder(id: id, style: style)
    }
  }
}

// MARK: - Recorder (the same component Settings will use)

@MainActor @Observable final class RecorderState {
  static let shared = RecorderState()
  var recording: HotkeyID?
  var message: [HotkeyID: String] = [:]
  var monitor: Any?

  func start(_ id: HotkeyID) {
    stop()
    recording = id
    message[id] = nil
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      self?.handle(e, id) == true ? nil : e
    }
  }

  func stop() {
    if let m = monitor { NSEvent.removeMonitor(m) }
    monitor = nil
    recording = nil
  }

  func handle(_ e: NSEvent, _ id: HotkeyID) -> Bool {
    let code = Int(e.keyCode)
    let mods = e.modifierFlags.intersection([.command, .shift, .option, .control])
    if code == kVK_Escape && mods.isEmpty { stop(); return true }
    if (code == kVK_Delete || code == kVK_ForwardDelete) && mods.isEmpty {
      if id == .capture { message[id] = "Capture always needs a shortcut" }
      else { Store.shared.setBinding(id, nil); stop() }
      return true
    }
    let s = Shortcut(keyCode: code, modifiers: mods)
    let isF = Shortcut.fKeys[code] != nil
    guard isF || mods.contains(.command) || mods.contains(.control) else {
      message[id] = "Use ⌘ or ⌃, or an F-key"; NSSound.beep(); return true
    }
    if Shortcut.system.contains(s) { message[id] = "\(s.display) belongs to macOS"; NSSound.beep(); return true }
    let other: HotkeyID = id == .capture ? .palette : .capture
    if Store.shared.binding(other) == s { message[id] = "Already used by the other Hotkey"; NSSound.beep(); return true }
    Store.shared.setBinding(id, s)
    Store.shared.note("Recorded \(s.display) for \(id)")
    stop()
    return true
  }
}

struct Recorder: View {
  enum Style { case pill, keycap }
  let id: HotkeyID
  let style: Style
  private var store: Store { .shared }
  private var rec: RecorderState { .shared }

  var body: some View {
    let recording = rec.recording == id
    let binding = store.binding(id)
    let inUse = binding != nil && !store.registered(id)
    let label = recording ? "Type shortcut…" : (binding?.display ?? "Record shortcut")
    VStack(alignment: style == .keycap ? .center : .trailing, spacing: 3) {
      Button { recording ? rec.stop() : rec.start(id) } label: {
        switch style {
        case .pill:
          Text(label)
            .font(.system(.callout, design: .rounded).weight(.medium))
            .foregroundStyle(recording ? Color.accentColor : inUse ? .orange : .primary)
            .frame(minWidth: 96)
            .padding(.horizontal, 10).padding(.vertical, 5)
        case .keycap:
          Text(recording ? "…" : (binding?.display ?? "–"))
            .font(.system(size: 22, weight: .semibold, design: .rounded))
            .foregroundStyle(recording ? Color.accentColor : inUse ? .orange : .primary)
            .frame(maxWidth: .infinity, minHeight: 52)
        }
      }
      .buttonStyle(.plain)
      .glassEffect(recording ? .regular.tint(.accentColor.opacity(0.25)).interactive() : .regular.interactive(),
                   in: RoundedRectangle(cornerRadius: style == .keycap ? 14 : 9))
      .overlay {
        if inUse && !recording {
          RoundedRectangle(cornerRadius: style == .keycap ? 14 : 9).stroke(.orange.opacity(0.7), lineWidth: 1)
        }
      }
      if let m = rec.message[id], recording {
        Text(m).font(.caption2).foregroundStyle(.red)
      } else if inUse {
        Text("In use by another app").font(.caption2).foregroundStyle(.orange)
      } else if recording {
        Text(id == .capture ? "Esc cancels" : "Esc cancels · ⌫ clears").font(.caption2).foregroundStyle(.secondary)
      }
    }
    .onAppear {
      // A default held by another app opens with the recorder ready, per the first-launch decision.
      if inUse && rec.recording == nil { rec.start(id) }
    }
  }
}
