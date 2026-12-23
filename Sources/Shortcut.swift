import Carbon.HIToolbox
import AppKit

// Register only Control-Option-M. No global keyboard monitor or Accessibility permission.
@MainActor
final class Shortcut {
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    func install() -> Bool {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x4D495858, id.id == 1 else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async { (NSApp.delegate as? AppDelegate)?.toggle() }
            return noErr
        }, 1, &spec, nil, &handler)
        guard status == noErr else { return false }
        let id = EventHotKeyID(signature:0x4D495858, id:1)
        return RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(controlKey | optionKey), id,
                                   GetApplicationEventTarget(), 0, &reference) == noErr
    }
    func stop() {
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
        reference = nil
        handler = nil
    }
}
