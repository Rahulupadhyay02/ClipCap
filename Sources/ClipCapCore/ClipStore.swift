import Foundation
import Combine

/// The single source of truth for clipboard history, observed by the UI.
///
/// The in-memory `items` array is updated on the main actor; all disk work
/// (SQLite writes, image encoding, thumbnailing, file deletion) runs on a
/// serial background queue so the main thread never blocks.
@MainActor
public final class ClipStore: ObservableObject {
    /// Lightweight previews, newest first. Use `fullItem(for:)` before pasting.
    @Published public private(set) var items: [ClipItem] = []
    /// Results of the latest search through text too long to keep in memory.
    @Published private var longMatches = LongMatches()

    public let database: ClipDatabase
    public let imageStore: ImageStore
    private let workQueue = DispatchQueue(label: "app.clipcap.store", qos: .utility)
    private let searchQueue = DispatchQueue(label: "app.clipcap.search", qos: .userInitiated)

    private struct LongMatches {
        var query = SearchQuery("")
        var ids = Set<Int64>()
    }

    public init(database: ClipDatabase, imageStore: ImageStore) {
        self.database = database
        self.imageStore = imageStore
    }

    /// The standard on-disk location: ~/Library/Application Support/ClipCap.
    /// A bare executable (run from Xcode or `swift run`) uses ClipCap-Dev
    /// instead, so development never touches the installed app's history.
    public static func supportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let isBundledApp = Bundle.main.bundleURL.pathExtension == "app"
        return base.appendingPathComponent(isBundledApp ? "ClipCap" : "ClipCap-Dev", isDirectory: true)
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
        let database = self.database
        let images = imageStore
        workQueue.async {
            // Only sweep when the database could really be read. Treating a
            // failed read as "no clips" would delete every saved image.
            guard let referenced = try? database.referencedImageNames() else { return }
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

        let rules = CaptureRules.current
        let limit = Preferences.historyLimit
        let database = self.database
        let images = self.imageStore
        workQueue.async { [weak self] in
            guard rules.allows(snapshot) else { return }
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

    /// Like `clearUnpinned`, but finishes before returning. Used when quitting.
    public func clearUnpinnedNow() {
        items.removeAll { !$0.isPinned }
        let database = self.database
        let images = self.imageStore
        workQueue.sync {
            if let removed = try? database.deleteUnpinned() {
                images.removeFiles(for: removed)
            }
        }
    }

    /// Removes unpinned clips copied or pasted since `start`.
    public func deleteUnpinned(since start: Date) {
        items.removeAll { !$0.isPinned && $0.createdAt >= start }
        let database = self.database
        let images = self.imageStore
        workQueue.async { [weak self] in
            if let removed = try? database.deleteUnpinned(since: start) {
                images.removeFiles(for: removed)
            }
            Self.publish(from: database, to: self)
        }
    }

    /// Deletes clips that have outlived the auto-delete time, if one is set.
    public func deleteExpired() {
        guard let cutoff = Preferences.expiryCutoff() else { return }
        let includePinned = Preferences.autoDeleteIncludesPinned
        let database = self.database
        let images = self.imageStore
        workQueue.async { [weak self] in
            guard let removed = try? database.deleteClips(olderThan: cutoff, includePinned: includePinned),
                  !removed.isEmpty
            else { return }
            images.removeFiles(for: removed)
            Self.publish(from: database, to: self)
        }
    }

    /// How many clips the given auto-delete setting would remove right now.
    public func expiredCount(hours: Int, includePinned: Bool) -> Int {
        guard let cutoff = Preferences.expiryCutoff(hours: hours) else { return 0 }
        return items.filter { $0.createdAt < cutoff && (includePinned || !$0.isPinned) }.count
    }

    /// The complete clip (full text and formatting), or `nil` if it's gone.
    public func fullItem(for item: ClipItem) -> ClipItem? {
        guard let id = item.id else { return nil }
        return (try? database.fetch(id: id)) ?? nil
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
        let longIDs = longMatches.query == SearchQuery(query) ? longMatches.ids : []
        return Self.filter(items, query: query, filter: filter, pinnedOnTop: pinnedOnTop, alsoMatching: longIDs)
    }

    /// Searches the full text of clips that are only partly in memory. The
    /// results reach `visibleItems` as soon as they're ready.
    public func searchLongClips(_ text: String) {
        let query = SearchQuery(text)
        longMatches = LongMatches(query: query)
        guard !query.isEmpty else { return }
        let database = self.database
        searchQueue.async { [weak self] in
            guard let ids = try? database.longClipIDs(matching: query), !ids.isEmpty else { return }
            Self.publish(longMatches: ids, for: query, to: self)
        }
    }

    nonisolated private static func publish(longMatches ids: Set<Int64>, for query: SearchQuery, to store: ClipStore?) {
        guard let store else { return }
        Task { @MainActor in
            guard store.longMatches.query == query else { return }
            store.longMatches.ids = ids
        }
    }

    nonisolated public static func filter(
        _ items: [ClipItem],
        query: String,
        filter: ClipFilter,
        pinnedOnTop: Bool,
        alsoMatching longIDs: Set<Int64> = []
    ) -> [ClipItem] {
        let search = SearchQuery(query)

        var result = items.filter { item in
            guard filter.matches(item.kind) else { return false }
            if search.isEmpty || search.matches(item.searchableText) { return true }
            return item.id.map(longIDs.contains) ?? false
        }
        if pinnedOnTop {
            let pinned = result.filter(\.isPinned)
            let rest = result.filter { !$0.isPinned }
            result = pinned + rest
        }
        return result
    }
}
