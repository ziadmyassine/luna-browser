//
//  BrowserStore+Downloads.swift
//  BrowserKit
//
//  Reads and writes `v19`'s `downloads` table. See `Schema+Downloads.swift`.
//

import Foundation
import GRDB

public extension BrowserStore {

    /// Inserts or replaces the download's row.
    func save(_ download: DownloadRecord) async throws {
        try await pool.write { db in try download.save(db) }
    }

    func deleteDownload(id: UUID) async throws {
        _ = try await pool.write { db in try DownloadRecord.deleteOne(db, key: id) }
    }

    /// Every Space's, newest first.
    func downloads() async throws -> [DownloadRecord] {
        try await pool.read { db in
            try DownloadRecord.order(Column("startedAt").desc).fetchAll(db)
        }
    }
}
