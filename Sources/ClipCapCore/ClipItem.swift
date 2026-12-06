import Foundation
import GRDB

/// The kind of content a clip holds. Drives card styling and filtering.
public enum ClipKind: String, Codable, CaseIterable, Sendable {
    case text
    case richText
    case code
    case url
    case image
    case file

    /// Whether this kind belongs under the "Images" filter.
    public var isImage: Bool { self == .image }

    public var displayName: String {
        switch self {
        case .text: return "Text"
        case .richText: return "Rich text"
        case .code: return "Code"
        case .url: return "Link"
        case .image: return "Image"
        case .file: return "File"
        }
    }
}

/// One entry in the clipboard history.
///
/// Text payloads live in SQLite. Images live on disk (see `ImageStore`) and are
/// referenced by file name, so the in-memory history stays small.
public struct ClipItem: Identifiable, Equatable, Hashable, Codable, Sendable {
    public var id: Int64?
    public var kind: ClipKind
    /// Plain text for text-like kinds; newline-separated file paths for `.file`.
    public var text: String?
    /// Original RTF payload, kept so rich text can be pasted back with formatting.
    public var rtfData: Data?
    /// File name of the full-resolution image inside the images directory.
    public var imagePath: String?
    /// File name of the small JPEG thumbnail inside the images directory.
    public var thumbnailPath: String?
    public var imageWidth: Int?
    public var imageHeight: Int?
    /// Size of the original payload in bytes.
    public var byteSize: Int
    /// SHA-256 of the payload; used to de-duplicate repeated copies.
    public var contentHash: String
    public var sourceBundleID: String?
    public var sourceAppName: String?
    public var createdAt: Date
    public var isPinned: Bool

    public init(
        id: Int64? = nil,
        kind: ClipKind,
        text: String? = nil,
        rtfData: Data? = nil,
        imagePath: String? = nil,
        thumbnailPath: String? = nil,
        imageWidth: Int? = nil,
        imageHeight: Int? = nil,
        byteSize: Int = 0,
        contentHash: String,
        sourceBundleID: String? = nil,
        sourceAppName: String? = nil,
        createdAt: Date = Date(),
        isPinned: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.rtfData = rtfData
        self.imagePath = imagePath
        self.thumbnailPath = thumbnailPath
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.byteSize = byteSize
        self.contentHash = contentHash
        self.sourceBundleID = sourceBundleID
        self.sourceAppName = sourceAppName
        self.createdAt = createdAt
        self.isPinned = isPinned
    }

    /// File URLs for `.file` clips.
    public var fileURLs: [URL] {
        guard kind == .file, let text else { return [] }
        return text.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
    }

    /// Image file format, derived from the stored file extension (e.g. "PNG").
    public var imageFormat: String? {
        guard let imagePath else { return nil }
        let ext = (imagePath as NSString).pathExtension
        return ext.isEmpty ? nil : ext.uppercased()
    }

    /// Text used when matching a search query.
    public var searchableText: String {
        var parts: [String] = []
        if let text { parts.append(text) }
        if let sourceAppName { parts.append(sourceAppName) }
        if kind == .image { parts.append("image") }
        return parts.joined(separator: " ")
    }
}

// MARK: - GRDB persistence

extension ClipItem: FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "clip"

    public enum Columns {
        public static let id = Column("id")
        public static let kind = Column("kind")
        public static let contentHash = Column("contentHash")
        public static let createdAt = Column("createdAt")
        public static let isPinned = Column("isPinned")
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

/// The filter tabs shown at the bottom of the panel.
public enum ClipFilter: String, CaseIterable, Sendable {
    case all
    case text
    case images

    public var title: String {
        switch self {
        case .all: return "All"
        case .text: return "Text"
        case .images: return "Images"
        }
    }

    public func matches(_ kind: ClipKind) -> Bool {
        switch self {
        case .all: return true
        case .text: return !kind.isImage
        case .images: return kind.isImage
        }
    }

    public var next: ClipFilter {
        let all = ClipFilter.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }
}
