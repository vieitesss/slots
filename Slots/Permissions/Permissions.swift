import ApplicationServices
import Observation

/// The two permissions Slots can be missing, read from the system rather than
/// remembered: Screen Recording, which a capture needs, and Accessibility, which
/// lets Slots move System Settings' window beside its grant bar.
///
/// Nothing here asks for a permission. Slots never calls
/// `CGRequestScreenCaptureAccess()`: the grant comes from the user dragging the app
/// into System Settings, and `GrantFlow` is what shows them how.
@MainActor
@Observable
final class Permissions {
    /// The one set of permission readings in the app, so the menu bar icon, the
    /// Settings row, the capture gate, and the grant bar all read the same values.
    static let shared = Permissions()

    private(set) var screenRecording = false
    private(set) var accessibility = false

    /// The Screen Recording read in flight, if any. `SCShareableContent` is a round
    /// trip to the window server, so a second caller waits for the reading already
    /// running instead of reading a moment-old value or starting a third one.
    private var screenRecordingRead: Task<Void, Never>?

    init() {
        accessibility = AXIsProcessTrusted()
        Task { await refresh() }
    }

    /// Reads both permissions again. Screen Recording is read by asking
    /// `SCShareableContent` what it can see, and Accessibility by asking the AX
    /// layer whether this process is trusted.
    func refresh() async {
        accessibility = AXIsProcessTrusted()
        if let inFlight = screenRecordingRead {
            await inFlight.value
            return
        }
        let read = Task { @MainActor in
            screenRecording = await ScreenCapture.hasAccess()
        }
        screenRecordingRead = read
        await read.value
        screenRecordingRead = nil
    }
}
