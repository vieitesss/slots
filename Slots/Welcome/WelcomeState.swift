import Foundation

/// Whether the welcome card has been finished.
///
/// The flag is written by Done, and by nothing else: a "Quit & Reopen" during setup opens
/// the card again, and a launch after Done never opens it on its own (spec 24, story 139).
enum WelcomeState {
    /// The key in Slots' own defaults domain, `io.github.vieitesss.Slots`.
    static let finishedKey = "welcomeFinished"

    static var isFinished: Bool {
        UserDefaults.standard.bool(forKey: finishedKey)
    }

    static func markFinished() {
        UserDefaults.standard.set(true, forKey: finishedKey)
    }
}
