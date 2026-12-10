import Foundation

actor FileWriter {
    private struct Waiting {
        var data: @Sendable () async -> Data?
        var timer: Task<Void, Never>
    }

    private let storage: Storage
    private let delay: Duration
    private var waiting: [URL: Waiting] = [:]
    private var failure: (any Error)?

    init(storage: Storage, delay: Duration) {
        self.storage = storage
        self.delay = delay
    }

    func schedule(_ url: URL, bytesWhenWritten data: @escaping @Sendable () async -> Data?) {
        waiting[url]?.timer.cancel()
        let timer = Task { [delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self.fire(url)
        }
        waiting[url] = Waiting(data: data, timer: timer)
    }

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
