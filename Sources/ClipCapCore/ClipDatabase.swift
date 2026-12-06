import Foundation
import GRDB

/// SQLite-backed persistence for the clipboard history.
///
/// `DatabaseQueue` serialises access, so every method here is safe to call
/// from any thread. Callers keep writes off the main thread.
public final class ClipDatabase: @unchecked Sendable {
    private let dbQueue: DatabaseQueue

    /// Opens (or creates) the database at `url`. Pass `nil` for an in-memory
    /// database, which the unit tests use.
    public init(url: URL?) throws {
        var config = Configuration()
        config.label = "ClipCap.db"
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

    /// All clips, newest first.
    public func fetchAll() throws -> [ClipItem] {
        try dbQueue.read { db in
            try ClipItem
                .order(ClipItem.Columns.createdAt.desc)
                .fetchAll(db)
        }
    }

    public func count() throws -> Int {
        try dbQueue.read { db in try ClipItem.fetchCount(db) }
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

    /// Deletes one clip and returns it (so the caller can remove its image files).
    @discardableResult
    public func delete(id: Int64) throws -> ClipItem? {
        try dbQueue.write { db in
            guard let item = try ClipItem.fetchOne(db, key: id) else { return nil }
            _ = try item.delete(db)
            return item
        }
    }

    /// Deletes every unpinned clip and returns the removed clips.
    @discardableResult
    public func deleteUnpinned() throws -> [ClipItem] {
        try dbQueue.write { db in
            let doomed = try ClipItem
                .filter(ClipItem.Columns.isPinned == false)
                .fetchAll(db)
            _ = try ClipItem
                .filter(ClipItem.Columns.isPinned == false)
                .deleteAll(db)
            return doomed
        }
    }

    /// Keeps at most `limit` unpinned clips (pinned clips never count and are
    /// never removed). Returns the clips that were removed.
    @discardableResult
    public func prune(keepingUnpinned limit: Int) throws -> [ClipItem] {
        let limit = max(0, limit)
        return try dbQueue.write { db in
            let doomed = try ClipItem
                .filter(ClipItem.Columns.isPinned == false)
                .order(ClipItem.Columns.createdAt.desc)
                .limit(Int.max, offset: limit)
                .fetchAll(db)
            guard !doomed.isEmpty else { return [] }
            let ids = doomed.compactMap(\.id)
            _ = try ClipItem.deleteAll(db, keys: ids)
            return doomed
        }
    }
}
