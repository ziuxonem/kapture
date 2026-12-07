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
                let text = try await TextRecognizer.recognize(in: image)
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
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 440),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        window.title = "Kapture"
        window.contentView = NSHostingView(rootView: view)
        window.isReleasedWhenClosed = false
        window.level = .floating
        // Panels hide by default whenever the app isn't active, and macOS doesn't
        // always let a menu bar app activate itself — so the window would flash
        // and vanish. Keep it on screen regardless of activation.
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        resultWindow = window

        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        Log.write("result window shown (app active: \(NSApp.isActive))")
    }
}
