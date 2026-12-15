//
//  DownloadQueue.swift
//  Luna
//
//  How many downloads run at once, and which wait, oldest first. The waiting
//  ones are parked with their resume data (`DownloadItem.State.queued`); the
//  bookkeeping is here and the cancelling and resuming in `DownloadManager`.
//

import Foundation

struct DownloadQueue {

    enum Admission: Equatable {
        case run
        case park
    }

    /// `docs/research/DOWNLOADS.md`'s cap.
    static let defaultCap = 3
    var cap = defaultCap
    private(set) var waiting: [UUID] = []

    func hasRoom(running: Int) -> Bool {
        running < cap
    }

    /// A download with no strong validator cannot be continued from its resume
    /// data (`ResumePolicy`): parking it means asking the server for the file
    /// again later, which a one-time link may refuse. So it runs over the cap.
    func admit(running: Int, resumable: Bool) -> Admission {
        hasRoom(running: running) || !resumable ? .run : .park
    }

    mutating func park(_ id: UUID) {
        if !waiting.contains(id) { waiting.append(id) }
    }

    mutating func remove(_ id: UUID) {
        waiting.removeAll { $0 == id }
    }

    mutating func next() -> UUID? {
        waiting.isEmpty ? nil : waiting.removeFirst()
    }
}
