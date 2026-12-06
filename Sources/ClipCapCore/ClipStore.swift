import Foundation
import Combine

/// The single source of truth for clipboard history, observed by the UI.
///
/// The in-memory `items` array is updated on the main actor; all disk work
/// (SQLite writes, image encoding, thumbnailing, file deletion) runs on a
/// serial background queue so the main thread never blocks.
@MainActor
public final class ClipStore: ObservableObject {
    @Published public private(set) var items: [ClipItem] = []

    public let database: ClipDatabase
    public let imageStore: ImageStore
    private let workQueue = DispatchQueue(label: "app.clipcap.store", qos: .utility)

    public init(database: ClipDatabase, imageStore: ImageStore) {
        self.database = database
        self.imageStore = imageStore
    }

    /// The standard on-disk location: ~/Library/Application Support/ClipCap.
    public static func supportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("ClipCap", isDirectory: true)
    }

    public static func makeDefault() throws -> ClipStore {
        let dir = supportDirectory()
        let database = try ClipDatabase(url: dir.appendingPathComponent("history.sqlite"))
        let images = ImageStore(directory: dir.appendingPathComponent("Images", isDirectory: true))
        return ClipStore(database: database, imageStore: images)
    }

    // MARK: Loading

    public func load() {
        items = (try? database.fetchAll()) ?? []
        let referenced = Set(items.flatMap { [$0.imagePath, $0.thumbnailPath].compactMap { $0 } })
        let images = imageStore
        workQueue.async {
            images.removeOrphans(keeping: referenced)
        }
    }

    // MARK: Capture

    /// Stores a new clipboard snapshot (or bumps an identical older clip).
    public func ingest(_ snapshot: PasteboardSnapshot) {
        if PrivacyFilter.skipReason(
            types: snapshot.types,
            sourceBundleID: snapshot.sourceBundleID,
            ignorePasswordManagers: Preferences.ignorePasswordManagers,
            userIgnoredBundleIDs: Set(Preferences.ignoredAppBundleIDs)
        ) != nil {
            return
        }

        let limit = Preferences.historyLimit
        let database = self.database
        let images = self.imageStore
        workQueue.async { [weak self] in
            guard let hash = ClipFactory.fingerprint(snapshot) else { return }
            do {
                if try database.bumpExisting(hash: hash, at: snapshot.capturedAt) == nil {
                    guard let item = ClipFactory.makeItem(from: snapshot, hash: hash, imageStore: images) else {
                        return
                    }
                    try database.insertOrBump(item)
                    let removed = try database.prune(keepingUnpinned: limit)
                    images.removeFiles(for: removed)
                }
                Self.publish(from: database, to: self)
            } catch {
                NSLog("ClipCap: failed to store clip: \(error.localizedDescription)")
            }
        }
    }

    // MARK: Actions

    public func togglePin(_ item: ClipItem) {
        guard let id = item.id, let index = items.firstIndex(where: { $0.id == id }) else { return }
        let pinned = !items[index].isPinned
        items[index].isPinned = pinned
        let database = self.database
        workQueue.async { [weak self] in
            try? database.setPinned(id: id, pinned: pinned)
            Self.publish(from: database, to: self)
        }
    }

    public func delete(_ item: ClipItem) {
        guard let id = item.id else { return }
        items.removeAll { $0.id == id }
        let database = self.database
        let images = self.imageStore
        workQueue.async { [weak self] in
            if let removed = try? database.delete(id: id) {
                images.removeFiles(for: [removed])
            }
            Self.publish(from: database, to: self)
        }
    }

    /// Removes every unpinned clip. Pinned clips always survive.
    public func clearUnpinned() {
        items.removeAll { !$0.isPinned }
        let database = self.database
        let images = self.imageStore
        workQueue.async { [weak self] in
            if let removed = try? database.deleteUnpinned() {
                images.removeFiles(for: removed)
            }
            Self.publish(from: database, to: self)
        }
    }

    /// Moves a clip to the top of the history (after it was pasted).
    public func markUsed(_ item: ClipItem) {
        guard let id = item.id, let index = items.firstIndex(where: { $0.id == id }) else { return }
        let now = Date()
        var updated = items.remove(at: index)
        updated.createdAt = now
        items.insert(updated, at: 0)
        let database = self.database
        workQueue.async { [weak self] in
            try? database.touch(id: id, at: now)
            Self.publish(from: database, to: self)
        }
    }

    /// Applies a new history limit immediately.
    public func applyHistoryLimit(_ limit: Int) {
        let database = self.database
        let images = self.imageStore
        workQueue.async { [weak self] in
            guard let removed = try? database.prune(keepingUnpinned: limit), !removed.isEmpty else { return }
            images.removeFiles(for: removed)
            Self.publish(from: database, to: self)
        }
    }

    /// Re-reads the history (on the work queue) and publishes it on the main actor,
    /// so the UI always converges on what is actually stored.
    nonisolated private static func publish(from database: ClipDatabase, to store: ClipStore?) {
        guard let store, let all = try? database.fetchAll() else { return }
        Task { @MainActor in store.items = all }
    }

    // MARK: Querying

    /// Items matching a search query and filter tab, newest first.
    public func visibleItems(query: String, filter: ClipFilter, pinnedOnTop: Bool) -> [ClipItem] {
        Self.filter(items, query: query, filter: filter, pinnedOnTop: pinnedOnTop)
    }

    nonisolated public static func filter(
        _ items: [ClipItem],
        query: String,
        filter: ClipFilter,
        pinnedOnTop: Bool
    ) -> [ClipItem] {
        let terms = query
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)

        var result = items.filter { item in
            guard filter.matches(item.kind) else { return false }
            guard !terms.isEmpty else { return true }
            let haystack = item.searchableText
            return terms.allSatisfy {
                haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
        if pinnedOnTop {
            let pinned = result.filter(\.isPinned)
            let rest = result.filter { !$0.isPinned }
            result = pinned + rest
        }
        return result
    }
}
