import Carbon.HIToolbox

/// Registers ⇧⌘9 system-wide. Carbon hot keys need no Accessibility permission.
enum HotKey {
    nonisolated(unsafe) private static var action: () -> Void = {}

    /// Returns false if another app already owns the shortcut.
    static func register(_ action: @escaping () -> Void) -> Bool {
        self.action = action
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            HotKey.action()
            return noErr
        }, 1, &pressed, nil, nil)
        var reference: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x474C_4E54, id: 1) // "GLNT"
        return RegisterEventHotKey(UInt32(kVK_ANSI_9), UInt32(cmdKey | shiftKey), id,
                                   GetApplicationEventTarget(), 0, &reference) == noErr
    }
}
