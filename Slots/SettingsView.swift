import SwiftUI

struct SettingsView: View {
    @State private var loginItem = LoginItem()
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
        .task { await permissions.refresh() }
    }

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

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        guard let build = info?["CFBundleVersion"] as? String else { return "Slots \(short)" }
        return "Slots \(short) (\(build))"
    }
}
