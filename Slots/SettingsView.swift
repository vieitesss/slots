import SwiftUI

/// Settings: one pane, no tabs. The two Hotkey recorders, Open at login, the Screen
/// Recording status, and the app version at the bottom. There is no About window, so
/// this is the only place Slots shows its version.
struct SettingsView: View {
    @State private var loginItem = LoginItem()
    /// Which Hotkey recorder is listening, if any: one at a time.
    @State private var recording: HotkeyAction?

    private var hotkeys: Hotkeys { .shared }
    private var permissions: Permissions { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                hotkeyRow(.capture)
                hotkeyRow(.openPalette)
            }
            Divider()
            SettingsRow("Open at login", detail: loginItem.error) {
                Toggle("Open at login", isOn: Binding(
                    get: { loginItem.isOn },
                    set: { loginItem.set($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            Divider()
            screenRecordingRow
            Spacer(minLength: 0)
            Text(version)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(20)
        .frame(width: 420, height: 360)
        // Permissions only move on a read, and Settings is where the user comes back to
        // after granting in System Settings.
        .task { await permissions.refresh() }
    }

    /// One Hotkey: its recorder, the state registration left it in, and — for Open
    /// palette only — the clear button. Capture is rebound, never cleared.
    private func hotkeyRow(_ action: HotkeyAction) -> some View {
        SettingsRow(action.name, detail: detail(for: hotkeys.state(for: action))) {
            HStack(spacing: 6) {
                HotkeyRecorder(action: action, hotkeys: hotkeys, recording: $recording)
                if action == .openPalette {
                    clearOpenPalette
                }
            }
        }
    }

    /// What the row says about the binding registration ended up with. A registered
    /// Hotkey says nothing: the recorder already shows it.
    private func detail(for state: Hotkeys.State) -> String? {
        switch state {
        case .registered: nil
        case .inUseByAnotherApp: "In use by another app"
        case .cleared: "Off"
        case .refused(let reason): reason
        }
    }

    private var clearOpenPalette: some View {
        Button { hotkeys.clearOpenPalette() } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .disabled(hotkeys.settings.openPalette == nil)
        .help("Clear Open palette")
    }

    /// “Granted”, or “Not granted” with the way to fix it. Grant… starts the drag-bar
    /// flow, which opens the Screen Recording pane itself.
    private var screenRecordingRow: some View {
        SettingsRow(
            "Screen Recording",
            detail: permissions.screenRecording ? "Granted" : "Not granted"
        ) {
            if !permissions.screenRecording {
                Button("Grant…") { GrantFlow.start(.screenRecording) }
                    .controlSize(.small)
            }
        }
    }

    /// The version and build, from the app's own Info.plist.
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        guard let build = info?["CFBundleVersion"] as? String else { return "Slots \(short)" }
        return "Slots \(short) (\(build))"
    }
}
