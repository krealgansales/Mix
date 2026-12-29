import Carbon.HIToolbox
import AppKit

// Carbon captures only these combinations. Modifier releases and arrow events are handled locally.
@MainActor
final class Shortcut {
    static let digits = [kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_4,kVK_ANSI_5,
                         kVK_ANSI_6,kVK_ANSI_7,kVK_ANSI_8,kVK_ANSI_9,kVK_ANSI_0]
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var numbers: [EventHotKeyRef] = []
    private var monitor: Any?
    func install() -> Bool {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged,.keyDown,.leftMouseDown,.rightMouseDown]) { e in
            guard let delegate = NSApp.delegate as? AppDelegate else { return e }
            if e.type == .flagsChanged {
                delegate.quick.modifiersChanged(e.modifierFlags)
                return e
            }
            if e.type != .keyDown { delegate.quick.dismiss(); return e }
            // Directly delivered key events may bypass the system hot-key dispatcher.
            if e.modifierFlags.intersection([.command,.option,.control,.shift]) == .option,
               let index = Shortcut.digits.firstIndex(of:Int(e.keyCode)) {
                return delegate.selectApp(index) ? nil : e
            }
            return delegate.quick.handle(e) ? nil : e
        }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x4D495858 else { return OSStatus(eventNotHandledErr) }
            let key = Int(id.id)
            DispatchQueue.main.async {
                guard let delegate = NSApp.delegate as? AppDelegate else { return }
                if key == 1 { delegate.toggle() }
                else { delegate.selectApp(key - 10) }
            }
            return noErr
        }, 1, &spec, nil, &handler)
        guard status == noErr else { return false }
        let id = EventHotKeyID(signature:0x4D495858, id:1)
        return RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(controlKey | optionKey), id,
                                   GetApplicationEventTarget(), 0, &reference) == noErr
    }
    func enableNumbers(_ enabled: Bool) -> [Int] {
        for key in numbers { UnregisterEventHotKey(key) }
        numbers.removeAll()
        guard enabled else { return [] }
        var busy = [Int]()
        for (index,code) in Self.digits.enumerated() {
            let id = EventHotKeyID(signature:0x4D495858,id:UInt32(index+10))
            var key: EventHotKeyRef?
            if handler != nil, RegisterEventHotKey(UInt32(code), UInt32(optionKey), id,
                GetApplicationEventTarget(),0,&key) == noErr, let key { numbers.append(key) }
            else { busy.append((index+1)%10) }
        }
        return busy
    }
    func stop() {
        _ = enableNumbers(false)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
        reference = nil
        handler = nil
    }
}
