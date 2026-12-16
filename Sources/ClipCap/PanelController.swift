import AppKit
import Carbon.HIToolbox
import ClipCapCore
import SwiftUI

/// A borderless, non-activating floating panel.
///
/// `.nonactivatingPanel` lets the panel take keyboard focus (so you can type
/// in the search field) *without* activating ClipCap — the app you were
/// typing in stays frontmost, which is what makes auto-paste land in the
/// right place.
final class FloatingPanel: NSPanel {
    /// Gets first look at every key press while the panel is key.
    var keyHandler: (@MainActor (NSEvent) -> Bool)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let keyHandler, keyHandler(event) {
            return
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let keyHandler, keyHandler(event) { return true }

        // ClipCap has no visible menu bar, so wire up the standard editing
        // shortcuts for the search field by hand.
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, let chars = event.charactersIgnoringModifiers?.lowercased() {
            let action: Selector?
            switch chars {
            case "x": action = #selector(NSText.cut(_:))
            case "c": action = #selector(NSText.copy(_:))
            case "v": action = #selector(NSText.paste(_:))
            case "a": action = #selector(NSText.selectAll(_:))
            case "z": action = Selector(("undo:"))
            default: action = nil
            }
            if let action, NSApp.sendAction(action, to: nil, from: self) { return true }
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Owns the floating panel: showing, positioning, keyboard handling and pasting.
@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    static let panelSize = NSSize(width: 380, height: 540)

    let viewModel: PanelViewModel
    private let panel: FloatingPanel
    private let store: ClipStore
    private let monitor: ClipboardMonitor
    private var previousApp: NSRunningApplication?

    var onOpenSettings: (() -> Void)?
    /// Called when auto-paste is on but Accessibility permission is missing.
    var onNeedsAccessibility: (() -> Void)?

    init(store: ClipStore, monitor: ClipboardMonitor) {
        self.store = store
        self.monitor = monitor
        self.viewModel = PanelViewModel(store: store)
        self.panel = FloatingPanel(contentRect: NSRect(origin: .zero, size: Self.panelSize))
        super.init()

        let hosting = NSHostingView(rootView: ClipPanelView(viewModel: viewModel, store: store))
        hosting.frame = NSRect(origin: .zero, size: Self.panelSize)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        panel.delegate = self
        panel.keyHandler = { [weak self] event in
            self?.handleKey(event) ?? false
        }

        viewModel.onPaste = { [weak self] item, plain in self?.paste(item, plainText: plain) }
        viewModel.onClose = { [weak self] in self?.hide() }
        viewModel.onOpenSettings = { [weak self] in
            self?.hide()
            self?.onOpenSettings?()
        }
    }

    var isVisible: Bool { panel.isVisible }

    func toggle() {
        if isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        // Remember the app in use now: the unlock prompt may change it.
        let front = NSWorkspace.shared.frontmostApplication
        if HistoryLock.shared.isOpen {
            present(over: front)
            return
        }
        HistoryLock.shared.authenticate(reason: "show your clipboard history") { [weak self] success, _ in
            guard success else { return }
            // Let the system prompt finish closing before the panel takes focus.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                self?.present(over: front)
            }
        }
    }

    private func present(over front: NSRunningApplication?) {
        store.deleteExpired()
        let isSelf = front?.processIdentifier == NSRunningApplication.current.processIdentifier
        previousApp = isSelf ? nil : front
        viewModel.prepareForShow()
        panel.setFrameOrigin(Self.origin(for: Self.panelSize))
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        viewModel.focusSearchField()
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        // Clicking anywhere else dismisses the panel, like a menu.
        hide()
    }

    // MARK: Pasting

    private func paste(_ item: ClipItem, plainText: Bool) {
        // Never send ⌘V unless the clip is really on the clipboard: it would
        // paste whatever was copied before.
        guard let full = store.fullItem(for: item),
              let changeCount = PasteEngine.write(full, plainText: plainText, imageStore: store.imageStore)
        else {
            NSSound.beep()
            viewModel.notice = Self.missingMessage(for: item.kind)
            return
        }

        let target = previousApp
        hide()
        monitor.ignore(changeCount: changeCount)
        store.markUsed(item)

        guard Preferences.autoPaste else { return }
        guard Accessibility.isTrusted else {
            onNeedsAccessibility?()
            return
        }

        if let target, !target.isActive, !target.isTerminated {
            target.activate(options: [])
        }
        // Give the target app a moment to regain focus before ⌘V arrives.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            PasteEngine.postCommandV()
        }
    }

    private static func missingMessage(for kind: ClipKind) -> String {
        switch kind {
        case .image: return "This image is no longer on disk"
        case .file: return "This file was moved or deleted"
        default: return "This clip is no longer available"
        }
    }

    // MARK: Keyboard

    private func handleKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let command = flags.contains(.command)
        let shift = flags.contains(.shift)
        let keyCode = Int(event.keyCode)

        switch keyCode {
        case kVK_DownArrow:
            viewModel.moveSelection(by: command ? 1_000 : 1)
            return true
        case kVK_UpArrow:
            viewModel.moveSelection(by: command ? -1_000 : -1)
            return true
        case kVK_PageDown:
            viewModel.moveSelection(by: 5)
            return true
        case kVK_PageUp:
            viewModel.moveSelection(by: -5)
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            viewModel.pasteSelected(invertPlainText: shift)
            return true
        case kVK_Escape:
            if viewModel.query.isEmpty {
                hide()
            } else {
                viewModel.clearQuery()
            }
            return true
        case kVK_Tab:
            viewModel.cycleFilter(backwards: shift)
            return true
        case kVK_Delete where command, kVK_ForwardDelete where command:
            viewModel.deleteSelected()
            return true
        case kVK_ANSI_P where command:
            viewModel.togglePinSelected()
            return true
        case kVK_ANSI_Comma where command:
            viewModel.onOpenSettings?()
            return true
        case kVK_ANSI_W where command:
            hide()
            return true
        default:
            break
        }

        if command, let number = Self.digit(for: keyCode) {
            viewModel.quickPaste(index: number - 1, invertPlainText: shift)
            return true
        }
        return false
    }

    private static func digit(for keyCode: Int) -> Int? {
        switch keyCode {
        case kVK_ANSI_1, kVK_ANSI_Keypad1: return 1
        case kVK_ANSI_2, kVK_ANSI_Keypad2: return 2
        case kVK_ANSI_3, kVK_ANSI_Keypad3: return 3
        case kVK_ANSI_4, kVK_ANSI_Keypad4: return 4
        case kVK_ANSI_5, kVK_ANSI_Keypad5: return 5
        case kVK_ANSI_6, kVK_ANSI_Keypad6: return 6
        case kVK_ANSI_7, kVK_ANSI_Keypad7: return 7
        case kVK_ANSI_8, kVK_ANSI_Keypad8: return 8
        case kVK_ANSI_9, kVK_ANSI_Keypad9: return 9
        default: return nil
        }
    }

    // MARK: Positioning

    /// Where to put the panel: under the text caret if we can find it,
    /// otherwise near the mouse, always fully on screen.
    private static func origin(for size: NSSize) -> NSPoint {
        let margin: CGFloat = 8
        let mouse = NSEvent.mouseLocation
        var anchorRect: CGRect?

        switch Preferences.panelPosition {
        case .textCursor:
            anchorRect = Accessibility.caretRect()
                ?? CGRect(x: mouse.x, y: mouse.y, width: 1, height: 1)
        case .mouse:
            anchorRect = CGRect(x: mouse.x, y: mouse.y, width: 1, height: 1)
        case .center:
            anchorRect = nil
        }

        let reference = anchorRect.map { NSPoint(x: $0.midX, y: $0.midY) } ?? mouse
        let screen = NSScreen.screens.first(where: { NSMouseInRect(reference, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return .zero }

        var origin: NSPoint
        if let anchor = anchorRect {
            // Prefer opening below the anchor, flip above if there's no room.
            origin = NSPoint(x: anchor.minX - 16, y: anchor.minY - size.height - 6)
            if origin.y < visible.minY + margin {
                origin.y = anchor.maxY + 6
            }
        } else {
            origin = NSPoint(
                x: visible.midX - size.width / 2,
                y: visible.midY - size.height / 2 + visible.height * 0.08
            )
        }

        origin.x = min(max(origin.x, visible.minX + margin), visible.maxX - size.width - margin)
        origin.y = min(max(origin.y, visible.minY + margin), visible.maxY - size.height - margin)
        return origin
    }
}

/// UI state for the panel: search text, filter tab and keyboard selection.
@MainActor
final class PanelViewModel: ObservableObject {
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            selectedIndex = 0
            store.searchLongClips(query)
        }
    }
    @Published var filter: ClipFilter = .all {
        didSet { if filter != oldValue { selectedIndex = 0 } }
    }
    @Published var selectedIndex = 0 {
        didSet { if notice != nil { notice = nil } }
    }
    /// A short problem message shown in the footer, e.g. when a file is gone.
    @Published var notice: String?
    /// Bumped each time the panel opens; views use it to reset scroll position.
    @Published private(set) var showToken = 0

    let store: ClipStore
    weak var searchField: NSTextField?

    var onPaste: ((ClipItem, Bool) -> Void)?
    var onClose: (() -> Void)?
    var onOpenSettings: (() -> Void)?

    init(store: ClipStore) {
        self.store = store
    }

    var visibleItems: [ClipItem] {
        store.visibleItems(query: query, filter: filter, pinnedOnTop: Preferences.pinnedOnTop)
    }

    var selectedItem: ClipItem? {
        let items = visibleItems
        return items.indices.contains(selectedIndex) ? items[selectedIndex] : nil
    }

    func prepareForShow() {
        query = ""
        filter = .all
        selectedIndex = 0
        notice = nil
        searchField?.stringValue = ""
        showToken &+= 1
    }

    func focusSearchField() {
        guard let field = searchField else { return }
        field.window?.makeFirstResponder(field)
    }

    func clearQuery() {
        query = ""
        searchField?.stringValue = ""
    }

    func moveSelection(by delta: Int) {
        let count = visibleItems.count
        guard count > 0 else { return }
        selectedIndex = min(max(0, selectedIndex + delta), count - 1)
    }

    func cycleFilter(backwards: Bool) {
        let all = ClipFilter.allCases
        let index = all.firstIndex(of: filter) ?? 0
        let next = backwards ? (index - 1 + all.count) % all.count : (index + 1) % all.count
        filter = all[next]
    }

    private func usePlainText(invert: Bool) -> Bool {
        Preferences.pastePlainByDefault != invert
    }

    func paste(_ item: ClipItem, invertPlainText: Bool) {
        onPaste?(item, usePlainText(invert: invertPlainText))
    }

    func pasteSelected(invertPlainText: Bool) {
        guard let item = selectedItem else { return }
        paste(item, invertPlainText: invertPlainText)
    }

    func quickPaste(index: Int, invertPlainText: Bool) {
        let items = visibleItems
        guard items.indices.contains(index) else { NSSound.beep(); return }
        paste(items[index], invertPlainText: invertPlainText)
    }

    func togglePinSelected() {
        guard let item = selectedItem else { return }
        store.togglePin(item)
    }

    func delete(_ item: ClipItem) {
        store.delete(item)
        let count = visibleItems.count
        if selectedIndex >= count { selectedIndex = max(0, count - 1) }
    }

    func deleteSelected() {
        guard let item = selectedItem else { return }
        delete(item)
    }
}
