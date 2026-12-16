import Foundation
import GRDB

/// What's needed to clean up after a deleted clip: its image files.
///
/// Deletions never load the clip's text or formatting.
public struct RemovedClip: Decodable, FetchableRecord, Equatable, Sendable {
    public var id: Int64
    public var imagePath: String?
    public var thumbnailPath: String?
}

/// SQLite-backed persistence for the clipboard history.
///
/// `DatabaseQueue` serialises access, so every method here is safe to call
/// from any thread. Callers keep writes off the main thread.
public final class ClipDatabase: @unchecked Sendable {
    /// Characters of text kept in memory per clip. The rest stays on disk until
    /// the clip is pasted or searched.
    public static let previewLength = 10_000

    let dbQueue: DatabaseQueue

    /// Opens (or creates) the database at `url`. Pass `nil` for an in-memory
    /// database, which the unit tests use.
    public init(url: URL?) throws {
        var config = Configuration()
        config.label = "ClipCap.db"
        config.prepareDatabase { db in
            // Overwrite deleted clips with zeros instead of leaving their text
            // in the file's free pages.
            try db.execute(sql: "PRAGMA secure_delete = ON")
        }
        if let url {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            dbQueue = try DatabaseQueue(path: url.path, configuration: config)
        } else {
            dbQueue = try DatabaseQueue(configuration: config)
        }
        try Self.migrator.migrate(dbQueue)
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: ClipItem.databaseTableName) { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("kind", .text).notNull()
                t.column("text", .text)
                t.column("rtfData", .blob)
                t.column("imagePath", .text)
                t.column("thumbnailPath", .text)
                t.column("imageWidth", .integer)
                t.column("imageHeight", .integer)
                t.column("byteSize", .integer).notNull().defaults(to: 0)
                t.column("contentHash", .text).notNull().unique()
                t.column("sourceBundleID", .text)
                t.column("sourceAppName", .text)
                t.column("createdAt", .datetime).notNull().indexed()
                t.column("isPinned", .boolean).notNull().defaults(to: false).indexed()
            }
        }
        return migrator
    }

    // MARK: Reads

    /// All clips, newest first, as lightweight previews: long text is cut at
    /// `previewLength` and formatting is left out. Use `fetch(id:)` for the
    /// full clip. A row that can't be read is skipped, so one bad clip never
    /// hides the others.
    public func fetchAll() throws -> [ClipItem] {
        let sql = """
            SELECT id, kind,
                   CASE WHEN kind = 'file' THEN text ELSE substr(text, 1, \(Self.previewLength)) END AS text,
                   imagePath, thumbnailPath, imageWidth, imageHeight, byteSize, contentHash,
                   sourceBundleID, sourceAppName, createdAt, isPinned
            FROM clip
            ORDER BY createdAt DESC
            """
        return try dbQueue.read { db in
            var items: [ClipItem] = []
            let rows = try Row.fetchCursor(db, sql: sql)
            while let row = try rows.next() {
                if let item = try? ClipItem(row: row) { items.append(item) }
            }
            return items
        }
    }

    /// The complete clip, with its full text and formatting.
    public func fetch(id: Int64) throws -> ClipItem? {
        try dbQueue.read { db in try ClipItem.fetchOne(db, key: id) }
    }

    public func count() throws -> Int {
        try dbQueue.read { db in try ClipItem.fetchCount(db) }
    }

    /// Every image file any clip refers to, including clips this version can't read.
    public func referencedImageNames() throws -> Set<String> {
        try dbQueue.read { db in
            let names = try String.fetchAll(db, sql: """
                SELECT imagePath FROM clip WHERE imagePath IS NOT NULL
                UNION
                SELECT thumbnailPath FROM clip WHERE thumbnailPath IS NOT NULL
                """)
            return Set(names)
        }
    }

    /// Clips too long to be fully in memory whose complete text matches `query`.
    public func longClipIDs(matching query: SearchQuery) throws -> Set<Int64> {
        guard !query.isEmpty else { return [] }
        return try dbQueue.read { db in
            var ids = Set<Int64>()
            let rows = try Row.fetchCursor(
                db,
                sql: "SELECT id, text, sourceAppName FROM clip WHERE kind <> 'file' AND length(text) > ?",
                arguments: [Self.previewLength]
            )
            while let row = try rows.next() {
                let id: Int64 = row["id"]
                let text: String = row["text"]
                let app: String? = row["sourceAppName"]
                if query.matches(text + " " + (app ?? "")) { ids.insert(id) }
            }
            return ids
        }
    }

    // MARK: Writes

    /// If a clip with `hash` already exists, moves it to the top of the
    /// history (refreshes its date) and returns it. Returns `nil` otherwise.
    public func bumpExisting(hash: String, at date: Date = Date()) throws -> ClipItem? {
        try dbQueue.write { db in
            guard var existing = try ClipItem
                .filter(ClipItem.Columns.contentHash == hash)
                .fetchOne(db)
            else { return nil }
            existing.createdAt = date
            try existing.update(db)
            return existing
        }
    }

    /// Inserts a new clip, or bumps the existing one with the same hash.
    /// Returns the stored clip and whether it was newly inserted.
    @discardableResult
    public func insertOrBump(_ item: ClipItem) throws -> (item: ClipItem, inserted: Bool) {
        try dbQueue.write { db in
            if var existing = try ClipItem
                .filter(ClipItem.Columns.contentHash == item.contentHash)
                .fetchOne(db) {
                existing.createdAt = item.createdAt
                try existing.update(db)
                return (existing, false)
            }
            var newItem = item
            newItem.id = nil
            try newItem.insert(db)
            return (newItem, true)
        }
    }

    public func setPinned(id: Int64, pinned: Bool) throws {
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE clip SET isPinned = ? WHERE id = ?",
                arguments: [pinned, id]
            )
        }
    }

    public func touch(id: Int64, at date: Date = Date()) throws {
        try dbQueue.write { db in
            try db.execute(
                sql: "UPDATE clip SET createdAt = ? WHERE id = ?",
                arguments: [date, id]
            )
        }
    }

    // MARK: Deletes

    /// Deletes one clip and returns it (so the caller can remove its image files).
    @discardableResult
    public func delete(id: Int64) throws -> RemovedClip? {
        try remove(where: "id = ?", arguments: [id]).first
    }

    /// Deletes every unpinned clip and returns the removed clips.
    @discardableResult
    public func deleteUnpinned() throws -> [RemovedClip] {
        try remove(where: "isPinned = 0")
    }

    /// Deletes clips last copied or pasted before `cutoff`. Pinned clips stay
    /// unless `includePinned` is set.
    @discardableResult
    public func deleteClips(olderThan cutoff: Date, includePinned: Bool) throws -> [RemovedClip] {
        let scope = includePinned ? "" : " AND isPinned = 0"
        return try remove(where: "createdAt < ?" + scope, arguments: [cutoff])
    }

    /// Deletes unpinned clips copied or pasted since `start`.
    @discardableResult
    public func deleteUnpinned(since start: Date) throws -> [RemovedClip] {
        try remove(where: "createdAt >= ? AND isPinned = 0", arguments: [start])
    }

    /// Keeps at most `limit` unpinned clips (pinned clips never count and are
    /// never removed). Returns the clips that were removed.
    @discardableResult
    public func prune(keepingUnpinned limit: Int) throws -> [RemovedClip] {
        try remove(
            where: "id IN (SELECT id FROM clip WHERE isPinned = 0 ORDER BY createdAt DESC LIMIT -1 OFFSET ?)",
            arguments: [max(0, limit)]
        )
    }

    /// `condition` is always one of the fixed strings above, never user input.
    private func remove(
        where condition: String,
        arguments: StatementArguments = StatementArguments()
    ) throws -> [RemovedClip] {
        try dbQueue.write { db in
            let doomed = try RemovedClip.fetchAll(
                db,
                sql: "SELECT id, imagePath, thumbnailPath FROM clip WHERE " + condition,
                arguments: arguments
            )
            guard !doomed.isEmpty else { return [] }
            try db.execute(sql: "DELETE FROM clip WHERE " + condition, arguments: arguments)
            return doomed
        }
    }
}
