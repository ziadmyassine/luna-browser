//
//  DownloadPersistence.swift
//  Luna
//
//  Unfinished downloads written to `v19`'s table, so a quit or a crash does
//  not lose them. A §5.6 window's never are: its downloads go with it.
//

import BrowserKit
import Foundation

@MainActor
final class DownloadPersistence {

    private let store: BrowserStore
    /// Writes go out one after another, so a download's last state is the
    /// one left in the table.
    private var lastWrite: Task<Void, Never>?

    init(store: BrowserStore) {
        self.store = store
    }

    /// The row for `item`, or nil for one that is not kept: private, finished,
    /// cancelled, or not yet given a destination.
    static func record(for item: DownloadItem) -> DownloadRecord? {
        guard !item.isPrivate,
              let spaceID = item.spaceID,
              let destination = item.destination,
              let partial = item.partialURL,
              let url = item.request?.url
        else { return nil }
        let state: DownloadRecord.State
        var reason: String?
        switch item.state {
        case .inProgress: state = .inProgress
        case .paused, .queued: state = .paused
        case let .failed(why):
            state = .interrupted
            reason = why.rawValue
        case .finished, .cancelled: return nil
        }
        return DownloadRecord(
            id: item.id,
            spaceID: spaceID,
            url: url,
            pageURL: item.pageURL,
            method: item.request?.httpMethod ?? "GET",
            referer: item.request?.value(forHTTPHeaderField: "Referer"),
            requestedName: item.requestedName,
            destinationPath: destination.path(percentEncoded: false),
            partialPath: partial.path(percentEncoded: false),
            state: state,
            reason: reason,
            resumeData: item.resumeData,
            bytesReceived: item.progress?.completedUnitCount ?? item.bytesReceived,
            totalBytes: item.progress?.totalUnitCount ?? item.totalBytes,
            etag: item.etag,
            lastModified: item.lastModified,
            startedAt: item.startedAt
        )
    }

    /// Writes the item's row as it is now, or deletes it when the item is no
    /// longer one that is kept. `drain()` waits for it.
    func save(_ item: DownloadItem) {
        guard !item.isPrivate else { return }
        let id = item.id
        let record = Self.record(for: item)
        enqueue { store in
            if let record { try await store.save(record) } else { try await store.deleteDownload(id: id) }
        }
    }

    func delete(_ item: DownloadItem) {
        guard !item.isPrivate else { return }
        let id = item.id
        enqueue { store in try await store.deleteDownload(id: id) }
    }

    func records() async -> [DownloadRecord] {
        await lastWrite?.value
        return (try? await store.downloads()) ?? []
    }

    /// Waits for every write so far.
    func drain() async {
        await lastWrite?.value
    }

    private func enqueue(_ write: @escaping @Sendable (BrowserStore) async throws -> Void) {
        let previous = lastWrite
        let store = store
        lastWrite = Task {
            await previous?.value
            try? await write(store)
        }
    }
}
