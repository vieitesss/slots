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

    /// Whether a Screen Recording reading is in flight. `SCShareableContent` is a
    /// round trip to the window server, so overlapping readings are dropped rather
    /// than queued: the one that is running reports what is true.
    private var isReadingScreenRecording = false

    init() {
        accessibility = AXIsProcessTrusted()
        Task { await refresh() }
    }

    /// Reads both permissions again. Screen Recording is read by asking
    /// `SCShareableContent` what it can see, and Accessibility by asking the AX
    /// layer whether this process is trusted.
    func refresh() async {
        accessibility = AXIsProcessTrusted()
        guard !isReadingScreenRecording else { return }
        isReadingScreenRecording = true
        screenRecording = await ScreenCapture.hasAccess()
        isReadingScreenRecording = false
    }
}
