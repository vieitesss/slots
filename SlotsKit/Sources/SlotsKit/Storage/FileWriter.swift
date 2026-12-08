import Foundation

/// Writes files after a quiet pause, so a burst of edits reaches the disk once
/// (spec: "It debounces each file by about 0.5 s and flushes on Done, close, and quit.").
///
/// Each file has its own timer, and a newer write for the same file replaces the
/// one still waiting. The bytes are made when the write happens, never when it
/// was scheduled, so a write can only ever carry the newest state.
actor FileWriter {
    private struct Waiting {
        var data: @Sendable () async -> Data?
        var timer: Task<Void, Never>
    }

    private let storage: Storage
    private let delay: Duration
    private var waiting: [URL: Waiting] = [:]
    /// A write that failed while nothing was waiting for it; `flush()` reports it.
    private var failure: (any Error)?

    init(storage: Storage, delay: Duration) {
        self.storage = storage
        self.delay = delay
    }

    /// Writes `url` once it has been quiet for the debounce delay.
    func schedule(_ url: URL, data: @escaping @Sendable () async -> Data?) {
        waiting[url]?.timer.cancel()
        let timer = Task { [delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self.fire(url)
        }
        waiting[url] = Waiting(data: data, timer: timer)
    }

    /// Writes every file still waiting, and reports the first write that failed since the last flush.
    func flush() async throws {
        let writes = waiting
        waiting.removeAll()
        for entry in writes.values { entry.timer.cancel() }
        for (url, entry) in writes { await write(url, entry.data) }
        if let failure {
            self.failure = nil
            throw failure
        }
    }

    private func fire(_ url: URL) async {
        guard let entry = waiting.removeValue(forKey: url) else { return }
        await write(url, entry.data)
    }

    private func write(_ url: URL, _ data: @Sendable () async -> Data?) async {
        guard let bytes = await data() else { return }
        do {
            try storage.write(bytes, to: url)
        } catch {
            failure = failure ?? error
        }
    }
}
