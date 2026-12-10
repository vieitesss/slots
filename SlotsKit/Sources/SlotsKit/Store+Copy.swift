import Dispatch
import Foundation

/// Copy, Copy Image, Copy Comment, Copy Slot, and Copy Slot Comments (spec 371-406).
///
/// Every copy renders and writes its files away from the main actor, and waits for any re-render of
/// the Shots it copies, so a copy never writes the image an edit just replaced. The files it writes
/// are the ones drag-out gives: `copyFiles(for:)` and `copyFiles(forSlot:)` skip the pasteboard and
/// change nothing else.
extension Store {
    /// ⌘C on a Shot: the flattened image with its Comment band, or just the image with no Comment.
    public func copy(_ id: Shot.ID) async throws {
        clipboard.write(files: try await files(for: id, withBand: true))
    }

    /// Copy Image: the flattened image with no band.
    public func copyImage(_ id: Shot.ID) async throws {
        clipboard.write(files: try await files(for: id, withBand: false))
    }

    /// Copy Comment: the Comment as plain text. No Comment is nothing to copy.
    public func copyComment(_ id: Shot.ID) async throws {
        guard let shot = shots[id] else { throw RenderError.unknownShot(id) }
        guard shot.hasComment else { return }
        clipboard.write(text: shot.comment)
    }

    /// Copy Slot: one file per Shot, in Slot order, each with its own band.
    public func copySlot(_ slotNumber: Int) async throws {
        let files = try await files(forSlot: slotNumber)
        guard !files.isEmpty else { return }
        clipboard.write(files: files)
    }

    /// A marked Copy: one file per marked Shot of the Slot, in Slot order, each with its own band.
    ///
    /// It is Copy Slot narrowed to the marks: the bands count the marks (`1/3`…), the file names
    /// keep each Shot's place in the Slot, and a single mark copies exactly like Copy.
    public func copyShots(_ ids: [Shot.ID], ofSlot slotNumber: Int) async throws {
        let files = try await files(forSlot: slotNumber, keeping: Set(ids))
        guard !files.isEmpty else { return }
        clipboard.write(files: files)
    }

    /// Copy Slot Comments: every Comment under its `x/y` line, Shots without one skipped.
    public func copySlotComments(_ slotNumber: Int) async throws {
        let ordered = slot(at: slotNumber).shots
        var blocks: [String] = []
        for (index, id) in ordered.enumerated() where shots[id]?.hasComment == true {
            blocks.append("\(index + 1)/\(ordered.count)\n\(shots[id]?.comment ?? "")")
        }
        guard !blocks.isEmpty else { return }
        clipboard.write(text: blocks.joined(separator: "\n\n"))
    }

    /// The PNG files Copy would put on the pasteboard for one Shot, with the pasteboard untouched.
    public func copyFiles(for id: Shot.ID) async throws -> [URL] {
        try await files(for: id, withBand: true).map(\.url)
    }

    /// The PNG files Copy Slot would put on the pasteboard, in Slot order, pasteboard untouched.
    ///
    /// A Slot of one Shot copies exactly like Copy, with no label; a longer Slot labels every band
    /// `x/y` so the order survives the paste.
    public func copyFiles(forSlot slotNumber: Int) async throws -> [URL] {
        try await files(forSlot: slotNumber).map(\.url)
    }

    // MARK: - What can be copied

    /// Whether the Shot has a Comment, so Copy Comment is enabled.
    public func canCopyComment(_ id: Shot.ID) -> Bool {
        shots[id]?.hasComment ?? false
    }

    /// Whether the Slot has a Shot, so Copy Slot is enabled.
    public func canCopySlot(_ slotNumber: Int) -> Bool {
        !slot(at: slotNumber).shots.isEmpty
    }

    /// Whether any Shot in the Slot has a Comment, so Copy Slot Comments is enabled.
    public func canCopySlotComments(_ slotNumber: Int) -> Bool {
        slot(at: slotNumber).shots.contains { shots[$0]?.hasComment == true }
    }

    // MARK: - Writing

    /// One PNG a Copy writes, and the name it gets.
    private struct CopyJob: Sendable {
        let shot: Shot
        let band: CommentBand?
        let fileName: String

        /// The band a Comment asks for: its text, and a label when the Slot has more than one Shot.
        /// A Shot without a Comment still gets its label, so the paste keeps the Slot's order.
        static func band(for shot: Shot, label: String?) -> CommentBand? {
            if shot.hasComment { return CommentBand(text: shot.comment, label: label) }
            return label.map { CommentBand(text: "", label: $0) }
        }
    }

    private func files(for id: Shot.ID, withBand: Bool) async throws -> [ClipboardWriter.File] {
        guard let shot = shots[id] else { throw RenderError.unknownShot(id) }
        let place = place(of: id)
        let name = CopyFiles.fileName(
            slotName: slot(at: place.slot).name,
            slotNumber: place.slot,
            position: place.position
        )
        let band = withBand ? CopyJob.band(for: shot, label: nil) : nil
        return try await write([CopyJob(shot: shot, band: band, fileName: name)])
    }

    /// The Shots of the Slot, in order, each with its own band and file name.
    ///
    /// `keeping` narrows this to a set of Shots, which is what a marked Copy is: the labels count
    /// what is being copied, and the names keep each Shot's place in the Slot.
    private func files(forSlot slotNumber: Int, keeping kept: Set<Shot.ID>? = nil) async throws -> [ClipboardWriter.File] {
        let slot = slot(at: slotNumber)
        let ordered = slot.shots.filter { kept?.contains($0) ?? true }
        var jobs: [CopyJob] = []
        for (index, id) in ordered.enumerated() {
            guard let shot = shots[id] else { continue }
            let band = CopyJob.band(for: shot, label: ordered.count > 1 ? "\(index + 1)/\(ordered.count)" : nil)
            let position = (slot.shots.firstIndex(of: id) ?? index) + 1
            jobs.append(CopyJob(
                shot: shot,
                band: band,
                fileName: CopyFiles.fileName(slotName: slot.name, slotNumber: slotNumber, position: position)
            ))
        }
        return try await write(jobs)
    }

    /// The PNG files, written to a folder of their own under the Caches root.
    private func write(_ jobs: [CopyJob]) async throws -> [ClipboardWriter.File] {
        guard !jobs.isEmpty else { return [] }
        // Reading a Shot waits for its pending re-render, so the copy never writes what the render
        // replaced. Only the Shots being copied are waited for: another Slot's render in flight is
        // no business of this copy (spec story 122).
        var inputs: [CopyRenderer.Input] = []
        for job in jobs {
            inputs.append(CopyRenderer.Input(png: try await flattenedPNG(for: job.shot.id), band: job.band))
        }
        // The bytes are drawn before a file exists: a render that fails writes nothing.
        let pngs = try await CopyRenderer.pngs(for: inputs, ids: jobs.map(\.shot.id))
        // The sweep and the writes are file work, so they run off the main actor: a large Slot's
        // copy never blocks the editor (spec story 122).
        let copies = self.copies
        let kept = clipboard.copiedFolders()
        let urls: [URL] = try await Task.detached(priority: .userInitiated) {
            #if DEBUG
            // What the hop is for: no copy file work on the main thread.
            dispatchPrecondition(condition: .notOnQueue(.main))
            #endif
            return try copies.write(zip(jobs.map(\.fileName), pngs).map { (name: $0, png: $1) }, keeping: kept)
        }.value
        return zip(urls, pngs).map { ClipboardWriter.File(url: $0, png: $1) }
    }

    /// The Slot a Shot copies from, and its position there, for its file name.
    ///
    /// The pending Shot is in no Slot yet, so it copies as the next Shot of the Current Slot.
    private func place(of id: Shot.ID) -> (slot: Int, position: Int) {
        let slot = slotHolding(id) ?? library.currentSlot
        let ordered = self.slot(at: slot).shots
        return (slot, (ordered.firstIndex(of: id) ?? ordered.count) + 1)
    }

    private func slot(at number: Int) -> Slot {
        library.slots[number - 1]
    }
}
