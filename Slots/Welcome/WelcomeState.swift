import Foundation

enum WelcomeState {
    static let finishedKey = "welcomeFinished"

    static var isFinished: Bool {
        UserDefaults.standard.bool(forKey: finishedKey)
    }

    static func markFinished() {
        UserDefaults.standard.set(true, forKey: finishedKey)
    }
}
