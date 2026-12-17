//
//  Schema+Downloads.swift
//  BrowserKit
//
//  `v19`, the downloads that outlive the app: a download Luna was quit or
//  crashed in the middle of, kept with WebKit's resume data until it finishes
//  or the user clears it (docs/plans/downloads-manager.md, step 1).
//

import Foundation
import GRDB

/// One unfinished download. Finished ones are not kept: the file is the record.
public struct DownloadRecord: Codable, Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "downloads"

    public enum State: String, Codable, Sendable {
        /// Running when last written. Read back at launch, it means Luna did not
        /// get to stop it: a crash, which leaves no resume data.
        case inProgress
        /// Stopped with resume data, by a quit.
        case paused
        /// Failed on its own: the network, the disk, the server.
        case interrupted
    }

    public var id: UUID
    public var spaceID: UUID
    public var url: URL
    public var pageURL: URL?
    public var method: String
    public var referer: String?
    /// The name an extension asked for, which a restart keeps.
    public var requestedName: String?
    /// Where the file goes once it is whole.
    public var destinationPath: String
    /// Where WebKit writes until then.
    public var partialPath: String
    public var state: State
    public var reason: String?
    public var resumeData: Data?
    public var bytesReceived: Int64
    /// −1 when the server sent no length.
    public var totalBytes: Int64
    public var etag: String?
    public var lastModified: String?
    public var startedAt: Date

    public init(
        id: UUID,
        spaceID: UUID,
        url: URL,
        pageURL: URL? = nil,
        method: String = "GET",
        referer: String? = nil,
        requestedName: String? = nil,
        destinationPath: String,
        partialPath: String,
        state: State,
        reason: String? = nil,
        resumeData: Data? = nil,
        bytesReceived: Int64 = 0,
        totalBytes: Int64 = -1,
        etag: String? = nil,
        lastModified: String? = nil,
        startedAt: Date
    ) {
        self.id = id
        self.spaceID = spaceID
        self.url = url
        self.pageURL = pageURL
        self.method = method
        self.referer = referer
        self.requestedName = requestedName
        self.destinationPath = destinationPath
        self.partialPath = partialPath
        self.state = state
        self.reason = reason
        self.resumeData = resumeData
        self.bytesReceived = bytesReceived
        self.totalBytes = totalBytes
        self.etag = etag
        self.lastModified = lastModified
        self.startedAt = startedAt
    }
}

extension Schema {

    /// `v19` — goes with its Space, whose cookies a resume needs. Not synced, and not
    /// in `SyncSQL.tracked`: the paths are this Mac's.
    static func rememberUnfinishedDownloads(_ db: Database) throws {
        try db.execute(sql: """
        CREATE TABLE IF NOT EXISTS downloads (
            id BLOB PRIMARY KEY NOT NULL,
            spaceID BLOB NOT NULL REFERENCES spaces(id) ON DELETE CASCADE,
            url TEXT NOT NULL,
            pageURL TEXT,
            method TEXT NOT NULL,
            referer TEXT,
            requestedName TEXT,
            destinationPath TEXT NOT NULL,
            partialPath TEXT NOT NULL,
            state TEXT NOT NULL,
            reason TEXT,
            resumeData BLOB,
            bytesReceived INTEGER NOT NULL,
            totalBytes INTEGER NOT NULL,
            etag TEXT,
            lastModified TEXT,
            startedAt DATETIME NOT NULL
        )
        """)
        try db.execute(sql: "CREATE INDEX IF NOT EXISTS downloads_spaceID ON downloads(spaceID)")
    }
}
