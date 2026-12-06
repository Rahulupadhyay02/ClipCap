import ClipCapCore
import SwiftUI

/// One history card: code, text, link, image or file.
struct ClipCardView: View {
    let item: ClipItem
    let index: Int
    let isSelected: Bool
    let imageStore: ImageStore
    var onPaste: () -> Void
    var onPin: () -> Void
    var onDelete: () -> Void

    @State private var isHovering = false
    private let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            headerRow
            content
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Color.primary.opacity(isSelected ? 0.11 : (isHovering ? 0.085 : 0.055))))
        .overlay(
            shape.strokeBorder(
                isSelected ? Color.accentColor : Color.primary.opacity(0.06),
                lineWidth: isSelected ? 2 : 1
            )
        )
        .overlay(alignment: .bottomTrailing) { trailingAccessory }
        .contentShape(shape)
        .onHover { isHovering = $0 }
        .onTapGesture(perform: onPaste)
        .contextMenu {
            Button("Paste", action: onPaste)
            Button(item.isPinned ? "Unpin" : "Pin", action: onPin)
            Divider()
            Button("Delete", role: .destructive, action: onDelete)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    // MARK: Header

    private var headerRow: some View {
        HStack(spacing: 5) {
            Image(systemName: kindSymbol)
                .font(.system(size: 10, weight: .semibold))
            Text(kindLabel)
                .lineLimit(1)
            Spacer(minLength: 8)
            if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.orange)
                    .help("Pinned — kept across restarts and history clears")
            }
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(RelativeTime.string(from: item.createdAt, now: context.date))
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }

    private var kindLabel: String {
        if let app = item.sourceAppName, !app.isEmpty {
            return "\(item.kind.displayName) · \(app)"
        }
        return item.kind.displayName
    }

    private var kindSymbol: String {
        switch item.kind {
        case .text: return "text.alignleft"
        case .richText: return "textformat"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .url: return "link"
        case .image: return "photo"
        case .file: return "doc"
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .code:
            Text(SyntaxHighlighter.highlight(item))
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(6)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .url:
            Text(preview(maxLength: 300))
                .font(.system(size: 13))
                .foregroundStyle(Color.accentColor)
                .lineLimit(2)
                .truncationMode(.middle)
        case .image:
            imageContent
        case .file:
            fileContent
        case .text, .richText:
            Text(preview(maxLength: 600))
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var imageContent: some View {
        HStack(alignment: .center, spacing: 12) {
            if let name = item.thumbnailPath ?? item.imagePath {
                ThumbnailView(url: imageStore.url(for: name))
                    .frame(width: 104, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                    )
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.sourceAppName.map { "Image from \($0)" } ?? "Image")
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                if let w = item.imageWidth, let h = item.imageHeight, w > 0 {
                    Text("\(w) × \(h)\(item.imageFormat.map { " · \($0)" } ?? "")")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Text("File size · \(ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private var fileContent: some View {
        let urls = item.fileURLs
        return HStack(spacing: 10) {
            if let first = urls.first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: first.path))
                    .resizable()
                    .frame(width: 32, height: 32)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(urls.first?.lastPathComponent ?? "File")
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(urls.count > 1
                     ? "+ \(urls.count - 1) more"
                     : (urls.first?.deletingLastPathComponent().path ?? ""))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Spacer(minLength: 0)
        }
    }

    private func preview(maxLength: Int) -> String {
        let text = item.text ?? ""
        let clipped = text.count > maxLength ? String(text.prefix(maxLength)) + "…" : text
        return clipped.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Actions

    @ViewBuilder
    private var trailingAccessory: some View {
        if isHovering {
            HStack(spacing: 2) {
                CardIconButton(
                    symbol: item.isPinned ? "pin.slash" : "pin",
                    help: item.isPinned ? "Unpin" : "Pin (⌘P)",
                    action: onPin
                )
                CardIconButton(symbol: "trash", help: "Delete (⌘⌫)", action: onDelete)
            }
            .padding(3)
            .background(
                Capsule().fill(.ultraThinMaterial)
            )
            .padding(6)
        } else if index < 9 {
            Text("⌘\(index + 1)")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.tertiary)
                .padding(.trailing, 10)
                .padding(.bottom, 7)
        }
    }

    private var accessibilityText: String {
        switch item.kind {
        case .image:
            return "Image, \(item.imageWidth ?? 0) by \(item.imageHeight ?? 0)"
        case .file:
            return "File, \(item.fileURLs.first?.lastPathComponent ?? "")"
        default:
            return "\(item.kind.displayName), \(preview(maxLength: 120))"
        }
    }
}

private struct CardIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(hovering ? Color.primary : Color.secondary)
                .frame(width: 24, height: 22)
                .background(Circle().fill(Color.primary.opacity(hovering ? 0.12 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// Loads a thumbnail off the main thread and caches it.
struct ThumbnailView: View {
    let url: URL
    @State private var image: NSImage?

    init(url: URL) {
        self.url = url
        _image = State(initialValue: ThumbnailCache.shared.cached(url))
    }

    var body: some View {
        ZStack {
            Color.primary.opacity(0.06)
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.tertiary)
            }
        }
        .task(id: url) {
            if image == nil {
                image = await ThumbnailCache.shared.load(url)
            }
        }
    }
}

final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSURL, NSImage>()

    private init() {
        cache.countLimit = 300
    }

    func cached(_ url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    func load(_ url: URL) async -> NSImage? {
        if let hit = cached(url) { return hit }
        // Read the file off the main thread; Data is Sendable on every macOS version.
        let data = await Task.detached(priority: .userInitiated) {
            try? Data(contentsOf: url)
        }.value
        if let data, let image = NSImage(data: data) {
            cache.setObject(image, forKey: url as NSURL)
            return image
        }
        return nil
    }
}

/// "Just now", "2 mins ago", "Yesterday"…
enum RelativeTime {
    static func string(from date: Date, now: Date = Date()) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<45:
            return "Just now"
        case ..<3_600:
            let minutes = max(1, Int((seconds / 60).rounded()))
            return minutes == 1 ? "1 min ago" : "\(minutes) mins ago"
        case ..<86_400:
            let hours = Int(seconds / 3_600)
            return hours == 1 ? "1 hour ago" : "\(hours) hours ago"
        default:
            if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
            let days = Int(seconds / 86_400)
            if days < 7 { return "\(days) days ago" }
            return date.formatted(date: .abbreviated, time: .omitted)
        }
    }
}
