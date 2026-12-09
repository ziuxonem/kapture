import AppKit
import SwiftUI
import Carbon.HIToolbox

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var menu: NSMenu!
    private var resultWindow: NSWindow?
    private var isCapturing = false
    private let clipboardWatcher = ClipboardWatcher()
    private var doubleCopyItem: NSMenuItem!
    private var captureHotKey: HotKey?

    private static let doubleCopyKey = "translateOnDoubleCopy"
    private var doubleCopyEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.doubleCopyKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.doubleCopyKey) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Kapture used to be called Screen2Text: take over its ⌘C ⌘C setting once.
        if UserDefaults.standard.object(forKey: Self.doubleCopyKey) == nil,
           let old = UserDefaults(suiteName: "local.screen2text")?.object(forKey: Self.doubleCopyKey) as? Bool {
            doubleCopyEnabled = old
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: "Kapture")
            button.toolTip = "Click or ⌘⇧2: select area to translate · ⌘C ⌘C: translate copied text · Right-click: menu"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        menu = NSMenu()
        let captureItem = menu.addItem(withTitle: "Capture & Translate", action: #selector(startCapture),
                                       keyEquivalent: "2")
        captureItem.keyEquivalentModifierMask = [.command, .shift] // shown only; the global hotkey does the work
        captureItem.target = self
        menu.addItem(withTitle: "Translate Clipboard", action: #selector(translateClipboard), keyEquivalent: "")
            .target = self
        menu.addItem(.separator())
        doubleCopyItem = menu.addItem(withTitle: "Translate on ⌘C ⌘C", action: #selector(toggleDoubleCopy),
                                      keyEquivalent: "")
        doubleCopyItem.target = self
        doubleCopyItem.toolTip = "Press ⌘C twice quickly in any app to translate the copied text"
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Kapture", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        clipboardWatcher.onDoubleCopy = { [weak self] in self?.translateClipboard() }
        applyDoubleCopySetting()

        captureHotKey = HotKey(keyCode: kVK_ANSI_2, modifiers: cmdKey | shiftKey) { [weak self] in
            Log.write("hotkey ⌘⇧2 pressed")
            self?.startCapture()
        }
        if captureHotKey == nil {
            captureItem.keyEquivalent = "" // don't advertise a shortcut that isn't active
        }
    }

    @objc private func toggleDoubleCopy() {
        doubleCopyEnabled.toggle()
        applyDoubleCopySetting()
    }

    private func applyDoubleCopySetting() {
        doubleCopyItem.state = doubleCopyEnabled ? .on : .off
        if doubleCopyEnabled { clipboardWatcher.start() } else { clipboardWatcher.stop() }
    }

    @objc private func translateClipboard() {
        let text = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        Log.write("--- clipboard: \(text.count) chars")
        if text.isEmpty {
            showResult(original: "", error: "The clipboard has no text.")
        } else {
            showResult(original: text)
        }
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil // restore left-click action
        } else {
            startCapture()
        }
    }

    @objc private func startCapture() {
        guard !isCapturing else {
            Log.write("click ignored: a capture is already running")
            return
        }
        // Without Screen Recording permission macOS silently captures only the
        // wallpaper (other apps' windows are blanked out), so OCR finds nothing.
        guard CGPreflightScreenCaptureAccess() else {
            Log.write("no Screen Recording permission")
            requestScreenRecordingPermission()
            return
        }
        isCapturing = true
        Log.write("--- capture started")
        Task {
            defer { isCapturing = false }
            var captured: CGImage?
            do {
                guard let image = try await ScreenCapture.selectArea() else { return } // user pressed Esc
                captured = image
                let from = Languages.from
                let text = try await TextRecognizer.recognize(in: image,
                                                              language: from == Languages.auto ? nil : from)
                showResult(original: text, image: image)
            } catch {
                Log.write("error: \(error.localizedDescription)")
                showResult(original: "", image: captured, error: error.localizedDescription)
            }
        }
    }

    private func requestScreenRecordingPermission() {
        CGRequestScreenCaptureAccess() // adds the app to the list in System Settings
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Screen Recording permission needed"
        alert.informativeText = """
        Kapture needs Screen Recording access to read text from other apps' windows.

        Turn on Kapture in System Settings → Privacy & Security → Screen & System Audio Recording, \
        then quit and reopen Kapture.
        """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func showResult(original: String, image: CGImage? = nil, error: String? = nil) {
        resultWindow?.close()

        let model = ResultModel(original: original, image: image, error: error)
        let view = ResultView(model: model)
        let window = ResultPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 440),
            // Non-activating: the panel takes keyboard focus (so Esc works) without
            // pulling focus away from the app the user was in. Clicking elsewhere
            // then takes focus back from it, which drops it from the top (see ResultPanel).
            styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.title = "Kapture"
        window.contentView = NSHostingView(rootView: view)
        window.isReleasedWhenClosed = false
        window.level = .floating
        // Panels hide by default whenever the app isn't active; Kapture rarely is.
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        resultWindow = window

        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        // Start with no text box focused, so stray typing doesn't edit the text;
        // a click puts the cursor in one.
        DispatchQueue.main.async { window.makeFirstResponder(nil) }
        Log.write("result window shown (key: \(window.isKeyWindow))")
    }
}

/// The result window: floats above other windows while the user works with it, drops to
/// a normal window when they click elsewhere or switch apps, and closes on Esc.
final class ResultPanel: NSPanel {
    /// True while the user works in a result window: it floats from when it opens or is
    /// clicked until they click elsewhere or switch apps. (Kapture is never the frontmost
    /// app, since the panel doesn't activate it.)
    static var isInUse: Bool {
        NSApp.windows.contains { $0 is ResultPanel && $0.isVisible && $0.level == .floating }
    }

    private var clickMonitor: Any?
    private var appObserver: NSObjectProtocol?

    override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType,
                  defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
        // A click in another app or a switch to another app means the user moved on.
        // (Global monitors for mouse events need no Accessibility permission.)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in self?.dropFromTop("click elsewhere")
        }
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                self?.dropFromTop("switched to another app")
            }
        }
    }

    private func dropFromTop(_ reason: String) {
        guard level != .normal else { return }
        level = .normal
        Log.write("result window no longer on top (\(reason))")
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown { level = .floating }
        // Esc closes the window even while a text box has focus (a text box would
        // otherwise use it for word completion). Pop-up menus handle their own Esc.
        if event.type == .keyDown, event.keyCode == 53,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.function).isEmpty {
            cancelOperation(nil)
            return
        }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        dropFromTop("lost focus")
    }

    override func cancelOperation(_ sender: Any?) {
        Log.write("result window closed with Esc")
        close()
    }

    override func close() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        if let appObserver { NSWorkspace.shared.notificationCenter.removeObserver(appObserver) }
        clickMonitor = nil
        appObserver = nil
        super.close()
    }
}
