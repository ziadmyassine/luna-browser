import Foundation
import GRDB

// §10.4's splits, on disk (`v19`). What a split may hold is `Split`'s rule; this file keeps
// the rows in step with the tabs they name.

extension Split: FetchableRecord, PersistableRecord {
    public static let databaseTableName = "splits"
}

extension Schema {

    /// `v19` — one row per split. `tabIDs` and `fractions` are JSON, as `bookmarks.folderPath`
    /// is: a split's panes are only ever read and written whole. Not synced: no CloudKit
    /// record type declares it, and declaring one is a Production deploy. Goes with its Space.
    static func rememberSplits(_ db: Database) throws {
        try db.execute(sql: """
        CREATE TABLE IF NOT EXISTS splits (
            id BLOB PRIMARY KEY NOT NULL,
            spaceID BLOB NOT NULL REFERENCES spaces(id) ON DELETE CASCADE,
            tabIDs TEXT NOT NULL,
            axis TEXT NOT NULL,
            fractions TEXT NOT NULL
        )
        """)
        try db.execute(sql: "CREATE INDEX IF NOT EXISTS splits_on_spaceID ON splits(spaceID)")
    }
}

public extension BrowserStore {

    /// A Space's splits, each without the panes whose tab is gone, archived or in another
    /// Space. `delete(tabID:)` and an archiving `upsert` already keep the rows honest; this
    /// catches the paths that change `tabs` in SQL, which sync's applied deletes do.
    func splits(inSpace spaceID: UUID) async throws -> [Split] {
        try await pool.read { db in
            let open = try Set(UUID.fetchAll(
                db,
                sql: "SELECT id FROM tabs WHERE spaceID = ? AND archivedAt IS NULL",
                arguments: [spaceID]
            ))
            return try Split.fetchAll(db, sql: "SELECT * FROM splits WHERE spaceID = ? ORDER BY rowid", arguments: [spaceID])
                .compactMap { $0.keeping(open.contains) }
        }
    }

    /// Persists a split, taking its tabs out of any other split first. A split that
    /// normalises to fewer than two panes is deleted, because that is what it has become.
    func upsert(_ split: Split) async throws {
        try await pool.write { db in
            guard let split = split.normalised() else {
                try Split.deleteOne(db, key: split.id)
                return
            }
            for other in try Split.fetchAll(db) where other.id != split.id && other.tabIDs.contains(where: split.contains) {
                try Self.replace(other, with: other.yielding(to: split), in: db)
            }
            try split.upsert(db)
        }
    }

    /// Removes the split. Its tabs stay, as ordinary tabs.
    func deleteSplit(id: UUID) async throws {
        _ = try await pool.write { db in try Split.deleteOne(db, key: id) }
    }
}

extension BrowserStore {

    /// Takes `tabID` out of whichever split holds it, dissolving one left with a single pane.
    ///
    /// Scans every split rather than querying into the JSON: the table holds a row per split
    /// the user has open, which is a handful.
    static func releaseFromSplit(_ tabID: UUID, in db: Database) throws {
        for split in try Split.fetchAll(db) where split.contains(tabID) {
            try replace(split, with: split.removing(tabID), in: db)
        }
    }

    private static func replace(_ split: Split, with edited: Split?, in db: Database) throws {
        if let edited { try edited.update(db) } else { try split.delete(db) }
    }
}
