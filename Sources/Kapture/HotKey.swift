import Carbon.HIToolbox

/// A system-wide keyboard shortcut using Carbon's RegisterEventHotKey, which
/// needs no Accessibility or Input Monitoring permission.
@MainActor
final class HotKey {
    private var ref: EventHotKeyRef?
    private let action: () -> Void
    private static var handlers: [UInt32: HotKey] = [:]
    private static var nextID: UInt32 = 1
    private static var handlerInstalled = false

    /// - Parameters:
    ///   - keyCode: a virtual key code, e.g. `kVK_ANSI_2`
    ///   - modifiers: Carbon modifier flags, e.g. `cmdKey | shiftKey`
    init?(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        self.action = action
        Self.installHandler()

        let id = Self.nextID
        Self.nextID += 1
        let hotKeyID = EventHotKeyID(signature: OSType(0x5332_5458), id: id) // 'S2TX'
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr else {
            Log.write("hotkey registration failed (status \(status)); another app may use it")
            return nil
        }
        Self.handlers[id] = self
    }

    private static func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let id = hotKeyID.id
            MainActor.assumeIsolated { HotKey.handlers[id]?.action() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
