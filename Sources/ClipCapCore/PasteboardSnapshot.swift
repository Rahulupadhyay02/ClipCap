import AppKit
import CryptoKit

/// A raw, immutable copy of what was on the pasteboard at one `changeCount`.
///
/// Reading happens on the main thread (quickly); turning a snapshot into a
/// `ClipItem` (hashing, image encoding, thumbnails) happens in the background.
public struct PasteboardSnapshot: Sendable {
    public var changeCount: Int
    public var types: [String]
    public var string: String?
    public var rtfData: Data?
    public var imageData: Data?
    /// UTI of `imageData`, e.g. "public.png".
    public var imageType: String?
    public var fileURLs: [URL]
    public var sourceBundleID: String?
    public var sourceAppName: String?
    public var capturedAt: Date

    public init(
        changeCount: Int,
        types: [String],
        string: String? = nil,
        rtfData: Data? = nil,
        imageData: Data? = nil,
        imageType: String? = nil,
        fileURLs: [URL] = [],
        sourceBundleID: String? = nil,
        sourceAppName: String? = nil,
        capturedAt: Date = Date()
    ) {
        self.changeCount = changeCount
        self.types = types
        self.string = string
        self.rtfData = rtfData
        self.imageData = imageData
        self.imageType = imageType
        self.fileURLs = fileURLs
        self.sourceBundleID = sourceBundleID
        self.sourceAppName = sourceAppName
        self.capturedAt = capturedAt
    }

    /// nspasteboard.org: apps may name themselves as the source of a copy.
    static let sourceMarkerType = NSPasteboard.PasteboardType("org.nspasteboard.source")

    /// Image types we capture, in order of preference.
    static let imageTypes: [NSPasteboard.PasteboardType] = [
        .png,
        NSPasteboard.PasteboardType("public.jpeg"),
        .tiff,
    ]

    /// Reads the pasteboard defensively. Returns `nil` when there is nothing
    /// worth storing, or when the payload is larger than `maxBytes`.
    public static func read(
        from pasteboard: NSPasteboard = .general,
        maxBytes: Int = Limits.maxPayloadBytes
    ) -> PasteboardSnapshot? {
        let typeList = pasteboard.types ?? []
        let types = typeList.map(\.rawValue)
        guard !types.isEmpty else { return nil }

        // Who copied it? Prefer the explicit source marker, else the frontmost app.
        var sourceBundleID = pasteboard.string(forType: sourceMarkerType)
        var sourceName: String?
        if let bundleID = sourceBundleID,
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            sourceName = app.localizedName
        }
        if sourceBundleID == nil, let front = NSWorkspace.shared.frontmostApplication {
            sourceBundleID = front.bundleIdentifier
            sourceName = front.localizedName
        }

        var snapshot = PasteboardSnapshot(
            changeCount: pasteboard.changeCount,
            types: types,
            sourceBundleID: sourceBundleID,
            sourceAppName: sourceName
        )

        // Privacy-marked content: return just the type list so the caller can
        // apply the filter without ever reading the payload.
        if PrivacyFilter.markerTypes.contains(where: { types.contains($0) }) {
            return snapshot
        }

        // Files copied in Finder.
        if typeList.contains(.fileURL),
           let urls = pasteboard.readObjects(
               forClasses: [NSURL.self],
               options: [.urlReadingFileURLsOnly: true]
           ) as? [URL], !urls.isEmpty {
            snapshot.fileURLs = urls
            return snapshot
        }

        if let string = pasteboard.string(forType: .string), !string.isEmpty {
            guard string.utf8.count <= maxBytes else { return nil }
            snapshot.string = string
            if typeList.contains(.rtf), let rtf = pasteboard.data(forType: .rtf),
               rtf.count <= Limits.maxRichTextBytes {
                snapshot.rtfData = rtf
            }
            return snapshot
        }

        for type in imageTypes where typeList.contains(type) {
            guard let data = pasteboard.data(forType: type), !data.isEmpty else { continue }
            guard data.count <= maxBytes else { return nil }
            snapshot.imageData = data
            snapshot.imageType = type.rawValue
            return snapshot
        }

        return nil
    }
}

/// Defensive size caps so malformed or huge payloads can never hurt the app.
public enum Limits {
    /// Skip anything larger than 50 MB.
    public static let maxPayloadBytes = 50 * 1024 * 1024
    /// Rich-text payloads above 5 MB are stored as plain text only.
    public static let maxRichTextBytes = 5 * 1024 * 1024
}

public enum Hashing {
    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256(_ string: String) -> String {
        sha256(Data(string.utf8))
    }
}
