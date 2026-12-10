import AppKit
import SwiftUI

struct WelcomeView: View {
    enum Step: Int, CaseIterable {
        case permissions, shortcuts, openAtLogin

        var heading: String {
            switch self {
            case .permissions: "Welcome to Slots"
            case .shortcuts: "Shortcuts"
            case .openAtLogin: "Open at login"
            }
        }
    }

    static let size = CGSize(width: 400, height: 300)
    static let cornerRadius: CGFloat = 22

    @State private var step: Step = .permissions
    @State private var recording: HotkeyAction?
    @State private var openAtLogin = true

    private var hotkeys: Hotkeys { .shared }
    private var permissions: Permissions { .shared }

    var body: some View {
        VStack(spacing: 0) {
            header
            steps
            footer
        }
        .padding(18)
        .frame(width: Self.size.width, height: Self.size.height)
        .background {
            Color.clear
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
                .ignoresSafeArea()
        }
        .background(WindowReader { WelcomeWindow.adopt($0) })
        .task { await permissions.refresh() }
        .onChange(of: step) { _, newStep in
            if newStep == .permissions {
                Task { await permissions.refresh() }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(step.heading)
                .font(.system(size: 17, weight: .semibold))
            Text("Step \(step.rawValue + 1) of 3")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var steps: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                PermissionsStep(permissions: permissions) {
                    WelcomeWindow.bringToFront()
                }
                .frame(width: proxy.size.width, alignment: .top)
                ZStack(alignment: .top) {
                    if step == .shortcuts {
                        ShortcutsStep(hotkeys: hotkeys, recording: $recording)
                    }
                }
                .frame(width: proxy.size.width, alignment: .top)
                ZStack(alignment: .top) {
                    if step == .openAtLogin {
                        OpenAtLoginStep(isOn: $openAtLogin)
                    }
                }
                .frame(width: proxy.size.width, alignment: .top)
            }
            .offset(x: -CGFloat(step.rawValue) * proxy.size.width)
            .animation(.easeInOut(duration: 0.28), value: step)
        }
        .clipped()
    }

    private var footer: some View {
        HStack(spacing: 8) {
            dots
            Spacer(minLength: 12)
            if let previous = Step(rawValue: step.rawValue - 1) {
                Button("Back") { step = previous }
                    .buttonStyle(.glass)
                    .controlSize(.small)
            }
            Button(step == .openAtLogin ? "Done" : "Continue", action: advance)
                .buttonStyle(.glassProminent)
                .controlSize(.small)
                .keyboardShortcut(.defaultAction)
                .disabled(!canAdvance)
        }
        .font(.system(size: 12))
        .frame(height: 30)
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(Step.allCases, id: \.rawValue) { dot in
                Circle()
                    .fill(dot == step ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary))
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityLabel("Step \(step.rawValue + 1) of 3")
    }

    private var canAdvance: Bool {
        step != .shortcuts || hotkeys.capture == .registered
    }

    private func advance() {
        guard canAdvance else { return }
        guard let next = Step(rawValue: step.rawValue + 1) else {
            done()
            return
        }
        step = next
    }

    private func done() {
        WelcomeState.markFinished()
        let loginItem = LoginItem()
        if openAtLogin != loginItem.isOn {
            loginItem.set(openAtLogin)
        }
        WelcomeWindow.finish()
    }
}

private struct WindowReader: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> Reporter {
        let view = Reporter()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ view: Reporter, context: Context) {
        view.onWindow = onWindow
        view.report()
    }

    final class Reporter: NSView {
        var onWindow: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            report()
        }

        func report() {
            guard let window else { return }
            onWindow?(window)
        }
    }
}
