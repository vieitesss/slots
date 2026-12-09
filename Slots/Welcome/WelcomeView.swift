import AppKit
import SwiftUI

/// The first-launch welcome card: three short steps — Permissions, Shortcuts, Open at
/// login — on one glass card that never resizes.
///
/// The steps sit in a row and the card slides by the step's index, so a step arrives from
/// the side it comes from: going on slides from the right, Back from the left.
struct WelcomeView: View {
    /// The three steps, in order. The raw value is the card's index and its "Step N".
    enum Step: Int, CaseIterable {
        case permissions, shortcuts, openAtLogin

        /// The card's title on this step. Step 1 welcomes; the rest name the step.
        var heading: String {
            switch self {
            case .permissions: "Welcome to Slots"
            case .shortcuts: "Shortcuts"
            case .openAtLogin: "Open at login"
            }
        }
    }

    /// The card's content size, fixed so no step can change it (spec 24, First launch).
    static let size = CGSize(width: 400, height: 300)
    static let cornerRadius: CGFloat = 22

    @State private var step: Step = .permissions
    /// Which Hotkey recorder is listening, if any: one at a time.
    @State private var recording: HotkeyAction?
    /// Open at login as step 3 shows it: on by default (story 137). It is the user's
    /// answer and not macOS's state, because only Done registers the login item.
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
        // The glass is the window: it runs up under the title bar's strip, so the whole card
        // takes a click and no clear band is left above it. The content stays 400 × 300 in
        // the area below the strip.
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

    // MARK: - Header

    /// The app icon, the other steps' headings, and where setup has got to.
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

    // MARK: - Steps

    /// The three steps in a row, slid by the current one. The card is the window, so the
    /// row is clipped to it and nothing moves the glass.
    private var steps: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                PermissionsStep(permissions: permissions) {
                    WelcomeWindow.bringToFront()
                }
                .frame(width: proxy.size.width, alignment: .top)
                // Each slot keeps the card's width whether or not its step is the one
                // showing: the row is slid by the step, so a slot that gave up its width
                // would pull the step after it off the card.
                //
                // The recorders exist only while their step shows: one left behind would
                // keep the Hotkeys standing down for the rest of the session.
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

    // MARK: - Footer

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
                // ↩ continues, and finishes on the last step.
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

    /// Continue waits for a Capture binding that registered, so setup never ends unable to
    /// capture (spec 24, story 136). Permissions has no such gate (story 135).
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

    /// Done: the flag first, so a relaunch never reopens the card; then the login item the
    /// user confirmed; then the collapse into the Menu bar icon (stories 137–139).
    private func done() {
        WelcomeState.markFinished()
        // Only Done commits Open at login, and only when the answer differs from what macOS
        // has: closing the card or quitting on step 3 registers nothing. `set` keeps a
        // failure in `error` and re-reads what macOS holds, so setup still finishes.
        let loginItem = LoginItem()
        if openAtLogin != loginItem.isOn {
            loginItem.set(openAtLogin)
        }
        WelcomeWindow.finish()
    }
}

/// Hands the window SwiftUI made for the card to `WelcomeWindow`: the glass is drawn on a
/// clear window, and Done needs the card's frame to fly from.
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

        /// Reports the window once it is there. A view built before the window is made has
        /// none yet, and `viewDidMoveToWindow` is what catches that case.
        func report() {
            guard let window else { return }
            onWindow?(window)
        }
    }
}
