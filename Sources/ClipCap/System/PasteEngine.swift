import AppKit
import Carbon.HIToolbox
import ClipCapCore

/// Puts a clip back on the pasteboard and (optionally) pastes it by
/// simulating ⌘V in the app the user was working in.
enum PasteEngine {

    /// Writes `item` to the general pasteboard. Returns the new `changeCount`
    /// so the clipboard monitor can ignore ClipCap's own write, or `nil` (with
    /// the pasteboard untouched) when the clip's image or files are gone.
    @discardableResult
    static func write(
        _ item: ClipItem,
        plainText: Bool,
        imageStore: ImageStore,
        to pasteboard: NSPasteboard = .general
    ) -> Int? {
        switch item.kind {
        case .image:
            guard let name = item.imagePath, let data = imageStore.data(for: name) else {
                return nil
            }
            pasteboard.clearContents()
            let pbItem = NSPasteboardItem()
            let type: NSPasteboard.PasteboardType = name.lowercased().hasSuffix(".jpg")
                ? NSPasteboard.PasteboardType("public.jpeg")
                : .png
            pbItem.setData(data, forType: type)
            // Some older apps only accept TIFF; generate it lazily, only if asked.
            let provider = LazyTIFFProvider(source: data)
            LazyTIFFProvider.current = provider
            pbItem.setDataProvider(provider, forTypes: [.tiff])
            pasteboard.writeObjects([pbItem])

        case .file:
            let existing = item.fileURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !existing.isEmpty else { return nil }
            pasteboard.clearContents()
            pasteboard.writeObjects(existing as [NSURL])

        case .text, .richText, .code, .url:
            let text = item.text ?? ""
            pasteboard.clearContents()
            if !plainText, let rtf = item.rtfData {
                let pbItem = NSPasteboardItem()
                pbItem.setData(rtf, forType: .rtf)
                pbItem.setString(text, forType: .string)
                pasteboard.writeObjects([pbItem])
            } else {
                pasteboard.setString(text, forType: .string)
            }
        }
        return pasteboard.changeCount
    }

    /// Posts a synthetic ⌘V. Requires Accessibility permission.
    static func postCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        // Don't let keys the user is still physically holding leak into the paste.
        source?.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval
        )
        let vKey = CGKeyCode(kVK_ANSI_V)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cgSessionEventTap)
        keyUp?.post(tap: .cgSessionEventTap)
    }
}

/// Produces TIFF data for an image only when a receiving app asks for it.
final class LazyTIFFProvider: NSObject, NSPasteboardItemDataProvider {
    /// Keeps the active provider alive while it's on the pasteboard.
    static var current: LazyTIFFProvider?

    private let source: Data

    init(source: Data) {
        self.source = source
    }

    func pasteboard(
        _ pasteboard: NSPasteboard?,
        item: NSPasteboardItem,
        provideDataForType type: NSPasteboard.PasteboardType
    ) {
        guard type == .tiff, let tiff = NSImage(data: source)?.tiffRepresentation else { return }
        item.setData(tiff, forType: .tiff)
    }

    func pasteboardFinishedWithDataProvider(_ pasteboard: NSPasteboard) {
        if LazyTIFFProvider.current === self {
            LazyTIFFProvider.current = nil
        }
    }
}
