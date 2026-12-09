import AppKit
import SwiftUI

/// Step 1: the two permissions Slots may need, each with its own way to grant it.
///
/// Both rows are optional: Continue is always enabled, and Screen Recording can be turned
/// on later from the Menu bar icon (spec 24, stories 133–135).
struct PermissionsStep: View {
    let permissions: Permissions
    /// Runs once a grant lands, so the card comes back in front of System Settings.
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

    /// “Allow…”, or the permission's granted state. The permission is on only when the
    /// drag flow says so, so the row's copy and the flow cannot disagree.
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

/// Step 2: both Hotkey recorders. Continue waits until Capture has a binding that
/// registered, so setup never ends unable to capture (spec 24, story 136).
struct ShortcutsStep: View {
    let hotkeys: Hotkeys
    /// Which recorder is listening. The card holds it, so leaving the step ends a recording.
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

    /// The same copy as Settings, so a binding held by another app reads the same in both
    /// windows. A registered Hotkey says nothing: the recorder already shows it.
    private func detail(for state: Hotkeys.State) -> String? {
        switch state {
        case .registered: nil
        case .inUseByAnotherApp: "In use by another app"
        case .cleared: "Off"
        case .refused(let reason): reason
        }
    }
}

/// Step 3: Open at login, on by default, and Done.
///
/// The switch holds the answer and nothing else does: Done is what registers or
/// unregisters the login item, so closing the card on this step leaves macOS untouched.
struct OpenAtLoginStep: View {
    /// The answer Done commits.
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
