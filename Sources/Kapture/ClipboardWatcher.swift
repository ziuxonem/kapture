import AppKit

/// Detects a quick double ⌘C (copying twice in a row) by watching the
/// pasteboard's change counter. Needs no Accessibility or Input Monitoring
/// permission, and never reads the clipboard's contents itself — only the
/// counter — so it doesn't trigger macOS's paste-privacy prompt on every copy.
@MainActor
final class ClipboardWatcher {
    var onDoubleCopy: (() -> Void)?

    /// Two copies closer than this count as a double ⌘C.
    private let maxGap: TimeInterval = 0.6
    /// Ignore changes closer than this: some apps write the clipboard twice
    /// for a single copy, a few milliseconds apart.
    private let minGap: TimeInterval = 0.075

    private var timer: Timer?
    private var lastCount = NSPasteboard.general.changeCount
    private var lastChange: Date?

    var isRunning: Bool { timer != nil }

    func start() {
        guard timer == nil else { return }
        lastCount = NSPasteboard.general.changeCount
        lastChange = nil
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        let count = NSPasteboard.general.changeCount
        guard count != lastCount else { return }
        lastCount = count

        // Copies made inside Kapture (its Copy buttons, ⌘C in its text boxes) don't count.
        if ResultPanel.isInUse || NSWorkspace.shared.frontmostApplication?.processIdentifier
            == ProcessInfo.processInfo.processIdentifier {
            lastChange = nil
            return
        }

        let now = Date()
        if let last = lastChange {
            let gap = now.timeIntervalSince(last)
            if gap < minGap { return } // same copy written twice; keep first time
            if gap <= maxGap {
                lastChange = nil // reset so a third ⌘C doesn't fire again
                Log.write(String(format: "double copy detected (gap %.0f ms)", gap * 1000))
                onDoubleCopy?()
                return
            }
        }
        lastChange = now
    }
}
