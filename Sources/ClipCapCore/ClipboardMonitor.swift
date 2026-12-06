import AppKit

/// Watches `NSPasteboard.general` for changes.
///
/// macOS has no clipboard-change notification, so we poll `changeCount` — an
/// integer read that costs almost nothing — and only read the payload when it
/// actually changes.
public final class ClipboardMonitor: NSObject {
    public var onChange: ((PasteboardSnapshot) -> Void)?
    public var isPaused = false

    private let pasteboard: NSPasteboard
    private let interval: TimeInterval
    private var timer: Timer?
    private var lastChangeCount: Int
    private var ignoredChangeCounts = Set<Int>()

    public init(pasteboard: NSPasteboard = .general, interval: TimeInterval = 0.4) {
        self.pasteboard = pasteboard
        self.interval = interval
        self.lastChangeCount = pasteboard.changeCount
        super.init()
    }

    public func start() {
        guard timer == nil else { return }
        lastChangeCount = pasteboard.changeCount
        let timer = Timer(
            timeInterval: interval,
            target: self,
            selector: #selector(poll),
            userInfo: nil,
            repeats: true
        )
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Tells the monitor to skip a change ClipCap made itself (when pasting).
    public func ignore(changeCount: Int) {
        ignoredChangeCounts.insert(changeCount)
    }

    @objc private func poll() {
        let count = pasteboard.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count

        let isOwnWrite = ignoredChangeCounts.contains(count)
        ignoredChangeCounts = ignoredChangeCounts.filter { $0 > count }
        if isOwnWrite { return }
        guard !isPaused else { return }
        guard let snapshot = PasteboardSnapshot.read(from: pasteboard) else { return }
        onChange?(snapshot)
    }
}
