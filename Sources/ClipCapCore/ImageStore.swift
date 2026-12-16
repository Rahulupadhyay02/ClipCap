import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Stores full-resolution images and small thumbnails on disk.
///
/// Only file names are kept in SQLite, so scrolling through dozens of
/// screenshots never loads full-size images into memory.
public final class ImageStore: @unchecked Sendable {
    public let directory: URL
    /// Longest edge of generated thumbnails, in pixels (2x the card size).
    public let thumbnailMaxPixel: Int

    public init(directory: URL, thumbnailMaxPixel: Int = 360) {
        self.directory = directory
        self.thumbnailMaxPixel = thumbnailMaxPixel
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public struct StoredImage: Sendable {
        public var fileName: String
        public var thumbnailName: String?
        public var width: Int
        public var height: Int
        public var byteSize: Int
    }

    public func url(for fileName: String) -> URL {
        directory.appendingPathComponent(fileName, isDirectory: false)
    }

    /// Saves image data. PNG and JPEG are written untouched; TIFF (large and
    /// uncompressed) is re-encoded as PNG. Returns `nil` for undecodable data.
    public func save(_ data: Data, type: String?) -> StoredImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0
        else { return nil }

        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0

        let id = UUID().uuidString
        let fileName: String
        let payload: Data

        switch type {
        case "public.png":
            fileName = "\(id).png"
            payload = data
        case "public.jpeg":
            fileName = "\(id).jpg"
            payload = data
        default:
            guard let png = Self.encode(source: source, as: UTType.png) else { return nil }
            fileName = "\(id).png"
            payload = png
        }

        do {
            try payload.write(to: url(for: fileName), options: .atomic)
        } catch {
            return nil
        }

        let thumbName = makeThumbnail(source: source, baseName: id)
        return StoredImage(
            fileName: fileName,
            thumbnailName: thumbName,
            width: width,
            height: height,
            byteSize: payload.count
        )
    }

    private func makeThumbnail(source: CGImageSource, baseName: String) -> String? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbnailMaxPixel,
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let name = "\(baseName)_thumb.png"
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, thumb, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        do {
            try (data as Data).write(to: url(for: name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    private static func encode(source: CGImageSource, as type: UTType) -> Data? {
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// Reads the full-resolution image data back (for pasting).
    public func data(for fileName: String) -> Data? {
        try? Data(contentsOf: url(for: fileName))
    }

    /// Removes the image and thumbnail files belonging to the given clips.
    public func removeFiles(for items: [RemovedClip]) {
        let fileManager = FileManager.default
        for item in items {
            for name in [item.imagePath, item.thumbnailPath].compactMap({ $0 }) {
                try? fileManager.removeItem(at: url(for: name))
            }
        }
    }

    /// Deletes image files that no clip references any more (e.g. after a crash).
    public func removeOrphans(keeping referenced: Set<String>) {
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where !referenced.contains(name) {
            try? fileManager.removeItem(at: url(for: name))
        }
    }
}
