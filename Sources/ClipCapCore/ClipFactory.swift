import Foundation

/// Turns a raw `PasteboardSnapshot` into a storable `ClipItem`.
public enum ClipFactory {

    /// A stable fingerprint of the snapshot's content, used for de-duplication.
    /// Returns `nil` when the snapshot holds nothing storable.
    public static func fingerprint(_ snapshot: PasteboardSnapshot) -> String? {
        if !snapshot.fileURLs.isEmpty {
            return Hashing.sha256("file:" + filePathsText(snapshot.fileURLs))
        }
        if let string = snapshot.string, !string.isEmpty {
            return Hashing.sha256("text:" + string)
        }
        if let data = snapshot.imageData, !data.isEmpty {
            return "image:" + Hashing.sha256(data)
        }
        return nil
    }

    /// Builds the clip. For images this writes the image and thumbnail to disk,
    /// so call it off the main thread.
    public static func makeItem(
        from snapshot: PasteboardSnapshot,
        hash: String,
        imageStore: ImageStore?
    ) -> ClipItem? {
        if !snapshot.fileURLs.isEmpty {
            let text = filePathsText(snapshot.fileURLs)
            return ClipItem(
                kind: .file,
                text: text,
                byteSize: text.utf8.count,
                contentHash: hash,
                sourceBundleID: snapshot.sourceBundleID,
                sourceAppName: snapshot.sourceAppName,
                createdAt: snapshot.capturedAt
            )
        }

        if let string = snapshot.string, !string.isEmpty {
            let kind = ContentClassifier.classify(text: string, hasRichText: snapshot.rtfData != nil)
            return ClipItem(
                kind: kind,
                text: string,
                rtfData: snapshot.rtfData,
                byteSize: string.utf8.count,
                contentHash: hash,
                sourceBundleID: snapshot.sourceBundleID,
                sourceAppName: snapshot.sourceAppName,
                createdAt: snapshot.capturedAt
            )
        }

        if let data = snapshot.imageData, let imageStore,
           let stored = imageStore.save(data, type: snapshot.imageType) {
            return ClipItem(
                kind: .image,
                imagePath: stored.fileName,
                thumbnailPath: stored.thumbnailName,
                imageWidth: stored.width,
                imageHeight: stored.height,
                byteSize: stored.byteSize,
                contentHash: hash,
                sourceBundleID: snapshot.sourceBundleID,
                sourceAppName: snapshot.sourceAppName,
                createdAt: snapshot.capturedAt
            )
        }

        return nil
    }

    static func filePathsText(_ urls: [URL]) -> String {
        urls.map(\.path).joined(separator: "\n")
    }
}
