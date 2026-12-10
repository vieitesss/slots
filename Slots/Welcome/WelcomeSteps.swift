import AppKit
import SwiftUI

struct PermissionsStep: View {
    let permissions: Permissions
    let onGranted: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsRow(
                "Accessibility",
                detail: "Optional. Lets Slots bring System Settings to the middle of your screen."
            ) {
                grant(.accessibility, isOn: permissions.accessibility)
            }
            SettingsRow(
                "Screen Recording",
                detail: "macOS will sometimes ask again. Choose Allow."
            ) {
                grant(.screenRecording, isOn: permissions.screenRecording)
            }
            if !permissions.screenRecording {
                Text("You can turn Screen Recording on later from the Menu bar icon.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 14)
        .padding(.horizontal, 2)
    }

    private func grant(_ permission: GrantFlow.Permission, isOn: Bool) -> some View {
        Group {
            if isOn {
                Text("Granted")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                Button("Allow…") {
                    GrantFlow.start(permission, onGranted: onGranted)
                }
                .controlSize(.small)
            }
        }
    }
}

struct ShortcutsStep: View {
    let hotkeys: Hotkeys
    @Binding var recording: HotkeyAction?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row(.capture)
            row(.openPalette)
            Spacer(minLength: 0)
        }
        .padding(.top, 14)
        .padding(.horizontal, 2)
    }

    private func row(_ action: HotkeyAction) -> some View {
        SettingsRow(action.name, detail: detail(for: hotkeys.state(for: action))) {
            HotkeyRecorder(action: action, hotkeys: hotkeys, recording: $recording)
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
}

struct OpenAtLoginStep: View {
    @Binding var isOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsRow(
                "Open at login",
                detail: "Slots is there after a restart."
            ) {
                Toggle("Open at login", isOn: $isOn)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 14)
        .padding(.horizontal, 2)
    }
}
