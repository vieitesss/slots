import AppKit
import SwiftUI

@main
struct SlotsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        settingsWindow
        welcomeWindow
    }

    /// SwiftUI owns the only way to open a `Window` scene, so AppKit code (the
    /// status menu) borrows it through `SettingsWindow.open`.
    private var settingsWindow: some Scene {
        SettingsWindow.open = {
            Activation.activate()
            openWindow(id: SettingsWindow.id)
        }
        return Window(SettingsWindow.title, id: SettingsWindow.id) {
            SettingsView()
        }
        .defaultLaunchBehavior(.suppressed)
        .windowResizability(.contentSize)
    }

    private var welcomeWindow: some Scene {
        WelcomeWindow.setOpener {
            Activation.activate()
            openWindow(id: WelcomeWindow.id)
        }
        return Window(WelcomeWindow.title, id: WelcomeWindow.id) {
            WelcomeView()
        }
        .defaultLaunchBehavior(.suppressed)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
    }
}
