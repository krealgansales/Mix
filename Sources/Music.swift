import AppKit

// The only supported target is an already running Music process. No scripts,
// launches, media library access, or interaction on the audio thread.
enum MusicCommand: Equatable {
    case connect(Float)
    case read
    case write(Int)
    func target(current:Int) -> Int {
        switch self {
        case .connect(let gain):
            return Int((Float(current) * min(1,max(0,gain))).rounded())
        case .read: return current
        case .write(let v): return min(100,max(0,v))
        }
    }

    // A denied read must leave the existing tap and player untouched. Once a
    // write is acknowledged, don't depend on another read to release the tap.
    func execute(read:() throws -> Int, write:(Int) throws -> Void) throws -> Int {
        if case .write = self {
            let value = target(current:0)
            try write(value)
            return value
        }
        let current = try read()
        guard (0...100).contains(current) else { throw NSError(domain:"Mix.Music",code:-1700) }
        let value = target(current:current)
        if current != value { try write(value) }
        return value
    }
}

enum MusicEvents {
    static let id = "com.apple.Music"
    static let queue = DispatchQueue(label:"app.mix.music",qos:.userInitiated)
    typealias Descriptor = NSAppleEventDescriptor
    static func event(pid:pid_t, value:Int?) throws -> Descriptor {
        let property = Descriptor.record()
        property.setDescriptor(Descriptor(typeCode:0x70726f70),forKeyword:0x77616e74) // want: prop
        property.setDescriptor(Descriptor(enumerated:0x70726f70),forKeyword:0x666f726d) // form: prop
        property.setDescriptor(Descriptor(typeCode:0x70566f6c),forKeyword:0x73656c64) // seld: pVol
        property.setDescriptor(Descriptor.null(),forKeyword:0x66726f6d) // from: application
        guard let specifier = property.coerce(toDescriptorType:0x6f626a20) else {
            throw NSError(domain:"Mix.Music",code:-1700)
        }
        let event = Descriptor(eventClass:0x636f7265,eventID:value == nil ? 0x67657464 : 0x73657464,
                               targetDescriptor:Descriptor(processIdentifier:pid),returnID:-1,transactionID:0)
        event.setParam(specifier,forKeyword:0x2d2d2d2d)
        if let value { event.setParam(Descriptor(int32:Int32(value)),forKeyword:0x64617461) }
        return event
    }
    private static func send(_ pid:pid_t, value:Int?) throws -> Descriptor {
        let reply = try event(pid:pid,value:value).sendEvent(options:[.waitForReply],timeout:2)
        if let number = reply.paramDescriptor(forKeyword:0x6572726e)?.int32Value, number != 0 {
            throw NSError(domain:"Mix.Music",code:Int(number))
        }
        return reply
    }
    private static func read(_ pid:pid_t) throws -> Int {
        let reply = try send(pid,value:nil)
        guard let number = reply.paramDescriptor(forKeyword:0x2d2d2d2d)?.coerce(toDescriptorType:0x6c6f6e67),
              (0...100).contains(number.int32Value) else { throw NSError(domain:"Mix.Music",code:-1700) }
        return Int(number.int32Value)
    }
    static func run(_ command:MusicCommand, pid:pid_t) throws -> Int {
        try command.execute(read:{ try read(pid) },write:{ _ = try send(pid,value:$0) })
    }
}
