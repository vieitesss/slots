import ApplicationServices
import Observation

@MainActor
@Observable
final class Permissions {
    static let shared = Permissions()

    private(set) var screenRecording = false
    private(set) var accessibility = false

    private var screenRecordingRead: Task<Void, Never>?

    init() {
        accessibility = AXIsProcessTrusted()
        Task { await refresh() }
    }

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
