import AppKit
import AudioToolbox
import CoreAudio

typealias ID = AudioObjectID
let system = ID(kAudioObjectSystemObject)
let output = kAudioObjectPropertyScopeOutput
let input = kAudioObjectPropertyScopeInput
let global = kAudioObjectPropertyScopeGlobal

enum HAL {
    static func address(_ selector: UInt32, _ scope: UInt32 = global) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: 0)
    }
    static func read<T>(_ id: ID, _ key: UInt32, _ initial: T, _ scope: UInt32 = global) -> T? {
        var addr = address(key, scope), value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let result = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &addr, 0, nil, &size, $0)
        }
        return result == noErr && size == MemoryLayout<T>.size ? value : nil
    }
    static func string(_ id: ID, _ key: UInt32) -> String? {
        guard let raw = read(id, key, Optional<Unmanaged<CFString>>.none) else { return nil }
        return raw?.takeRetainedValue() as String?
    }
    static func ids(_ id: ID, _ key: UInt32, _ scope: UInt32 = global) -> [ID] {
        readIDs(id,key,scope) ?? []
    }
    static func readIDs(_ id: ID, _ key: UInt32, _ scope: UInt32 = global) -> [ID]? {
        var addr = address(key, scope), bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &bytes) == noErr,
              bytes % 4 == 0 else { return nil }
        if bytes == 0 { return [] }
        var result = [ID](repeating: 0, count: Int(bytes/4))
        let status = result.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(id, &addr, 0, nil, &bytes, $0.baseAddress!)
        }
        guard status == noErr, bytes % 4 == 0, Int(bytes/4) <= result.count else { return nil }
        return Array(result.prefix(Int(bytes/4)))
    }
    static func writable(_ id: ID, _ key: UInt32) -> Bool {
        var addr = address(key, output), ok = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(id, &addr, &ok) == noErr && ok.boolValue
    }
    static func write<T>(_ id: ID, _ key: UInt32, _ value: T) -> Bool {
        var addr = address(key, output)
        return withUnsafePointer(to: value) {
            AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<T>.size), $0) == noErr
        }
    }
    static var device: ID { read(system, kAudioHardwarePropertyDefaultOutputDevice, ID(0)) ?? 0 }
}

struct Speaker: Equatable {
    let id: ID
    var uid: String?
    var name = Message.noDevice.text
    var volumeKey: UInt32?
    var volume: Float?
    var muted: Bool?
    var symbol = "speaker.wave.2.fill"
    init(_ device: ID = HAL.device) {
        id = device
        guard id != 0 else { return }
        uid = HAL.string(id, kAudioDevicePropertyDeviceUID)
        name = HAL.string(id, kAudioObjectPropertyName) ?? Message.output.text
        let lower = name.lowercased()
        if lower.contains("airpods") { symbol = lower.contains("pro") ? "airpodspro" : "airpods" }
        else if lower.contains("macbook") { symbol = "laptopcomputer" }
        else if lower.contains("headphone") || lower.contains("наушник") { symbol = "headphones" }
        for key in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar] {
            if HAL.writable(id, key), let v = HAL.read(id, key, Float(0), output), v.isFinite {
                volumeKey = key
                volume = min(1, max(0, v))
                break
            }
        }
        if HAL.writable(id, kAudioDevicePropertyMute), let m = HAL.read(id, kAudioDevicePropertyMute, UInt32(0), output) {
            muted = m != 0
        }
    }
}

struct Playback: Equatable {
    let pid: pid_t
    let bundle: String
    var processes: [ID]
    var active: Bool
    static func scan(device: ID, clients: [ID]) -> [Playback] {
        var found = [Playback]()
        for object in clients {
            guard let pid = HAL.read(object, kAudioProcessPropertyPID, pid_t(0)),
                  pid > 1, pid != getpid() else { continue }
            let devices = HAL.ids(object, kAudioProcessPropertyDevices, output)
            let playing = HAL.read(object, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1
            if !devices.isEmpty && !devices.contains(device) { continue }
            if devices.isEmpty && !playing { continue }
            let bundle = HAL.string(object, kAudioProcessPropertyBundleID) ?? ""
            found.append(Playback(pid: pid, bundle: bundle, processes: [object], active: playing))
        }
        return found
    }
}

struct Route: Equatable {
    let ids: [ID]
    let device: ID
    let level: Float
    var sampleRate: Double = 0

    func matches(_ other: Route) -> Bool {
        ids == other.ids && device == other.device && sampleRate == other.sampleRate
    }
}

// Hold a disappearing process for at most a quarter second during renegotiation.
// Never keep a tap after an explicit bypass, device switch, exit or reassignment.
struct RouteContinuity {
    private var previous = [String:Route]()
    private var since = [String:Double]()
    var waiting: Bool { !since.isEmpty }
    static func rate(_ reading:Double?, previous:Double, sameDevice:Bool) -> Double {
        if let reading, reading.isFinite, reading > 0 { return reading }
        return sameDevice ? previous : 0
    }
    mutating func resolve(_ requested:[String:Route], device:ID, levels:[String:Level],
                          clients:Set<ID>?, now:Double) -> [String:Route] {
        var result = requested
        var waitingSince = [String:Double]()
        let claimed = Set(requested.values.flatMap { $0.ids })
        for (key, old) in previous {
            guard requested[key] == nil, device != 0, old.device == device,
                  let level = levels[key]?.effective, level < 1,
                  clients.map({ $0.isSuperset(of:old.ids) }) ?? true,
                  claimed.isDisjoint(with:old.ids) else { continue }
            let start = since[key] ?? now
            guard now - start < 0.25 else { continue }
            waitingSince[key] = start
            result[key] = Route(ids:old.ids,device:device,level:level,sampleRate:old.sampleRate)
        }
        since = waitingSince
        previous = result
        return result
    }
}

struct StreamWatch {
    var lastProgress: Double
    var count: UInt32 = 0
    mutating func healthy(_ next: UInt32, at now: Double) -> Bool {
        if next != count {
            count = next
            lastProgress = now
        }
        // Ignore isolated discontinuities during Bluetooth format negotiation.
        return now - lastProgress < (count == 0 ? 3.0 : 1.2)
    }
}

struct AudioFailure: Error {
    let message: String
    let retryable: Bool
    init(_ message: String, retryable:Bool = true) {
        self.message = message
        self.retryable = retryable
    }
    static func tap(_ code:OSStatus) -> AudioFailure {
        let transient = [kAudioHardwareBadObjectError, kAudioHardwareBadDeviceError,
                         kAudioHardwareNotRunningError, kAudioHardwareUnspecifiedError].contains(code)
        let label = transient ? Message.stream.text : Message.access.text
        return AudioFailure("\(label) (\(code))",retryable:transient)
    }
}

final class Pipe {
    let route: Route
    private var tap: ID = 0
    private var aggregate: ID = 0
    private var proc: AudioDeviceIOProcID?
    private var state: OpaquePointer?
    private var started = false
    private var startedAt = 0.0
    private var watch = StreamWatch(lastProgress: 0)
    var stable: Bool { ProcessInfo.processInfo.systemUptime - startedAt > 15 }
    init(_ route: Route) { self.route = route }

    func set(_ level: Float) { if let state { GainSet(state, level) } }
    var counts: (irregular:UInt32, gaps:UInt32) {
        guard let state else { return (0,0) }
        return (GainIrregular(state), GainDiscontinuities(state))
    }
    var valid: Bool {
        guard let state else { return false }
        return watch.healthy(GainProgress(state), at: ProcessInfo.processInfo.systemUptime)
    }

    func start() throws {
        func check(_ code: OSStatus, _ step: String) throws {
            if code != noErr { throw AudioFailure("\(step) (\(code))") }
        }
        guard !route.ids.isEmpty, route.device != 0, HAL.device == route.device,
              let uid = HAL.string(route.device, kAudioDevicePropertyDeviceUID) else {
            throw AudioFailure(Message.changed.text)
        }
        let desc = CATapDescription(stereoMixdownOfProcesses: route.ids)
        desc.name = "Mix"
        desc.isPrivate = true
        desc.muteBehavior = .mutedWhenTapped
        let status = AudioHardwareCreateProcessTap(desc, &tap)
        guard status == noErr else { throw AudioFailure.tap(status) }
        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Mix",
            kAudioAggregateDeviceUIDKey: "app.mix.route." + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceMainSubDeviceKey: uid,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid, kAudioSubDeviceInputChannelsKey: 0] as [String:Any]],
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: desc.uuid.uuidString, kAudioSubTapDriftCompensationKey: true] as [String:Any]]
        ]
        try check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &aggregate), Message.failed.text)
        func format(_ stream: ID) -> AudioStreamBasicDescription? {
            guard let f = HAL.read(stream, kAudioStreamPropertyVirtualFormat, AudioStreamBasicDescription()),
                  f.mSampleRate.isFinite, f.mSampleRate > 0,
                  f.mFormatID == kAudioFormatLinearPCM, f.mBitsPerChannel == 32,
                  f.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                  f.mBytesPerFrame == 4 * f.mChannelsPerFrame else { return nil }
            return f
        }
        func ready() -> Bool {
            let sources = HAL.ids(aggregate, kAudioDevicePropertyStreams, input)
            let targets = HAL.ids(aggregate, kAudioDevicePropertyStreams, output)
            guard sources.count == 1, let src = format(sources[0]), src.mChannelsPerFrame == 2,
                  let first = targets.first, let dst = format(first), dst.mChannelsPerFrame > 0,
                  src.mSampleRate == dst.mSampleRate else { return false }
            return true
        }
        // Bluetooth can publish stream IDs before their formats have settled.
        for attempt in 0...12 {
            guard HAL.device == route.device else { throw AudioFailure(Message.changed.text) }
            if ready() { break }
            if attempt == 12 { throw AudioFailure(Message.stereo.text) }
            Thread.sleep(forTimeInterval:0.02)
        }
        guard let ptr = GainCreate(route.level) else { throw AudioFailure(Message.memory.text) }
        state = ptr
        try check(GainAttach(aggregate, ptr, &proc), Message.failed.text)
        guard let proc else { throw AudioFailure(Message.stream.text) }
        guard HAL.device == route.device else { throw AudioFailure(Message.changed.text) }
        try check(AudioDeviceStart(aggregate, proc), Message.stream.text)
        started = true
        startedAt = ProcessInfo.processInfo.systemUptime
        watch = StreamWatch(lastProgress: startedAt)
    }

    func stop() {
        if let proc {
            if started { AudioDeviceStop(aggregate, proc) }
            AudioDeviceDestroyIOProcID(aggregate, proc)
        }
        if aggregate != 0 { AudioHardwareDestroyAggregateDevice(aggregate) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        if let state { GainFree(state) }
        proc = nil
        state = nil
        aggregate = 0
        tap = 0
        started = false
    }
    deinit { stop() }
}

// Only the serial control queue may create, mutate or tear down audio devices.
final class Router {
    private let queue = DispatchQueue(label: "app.mix.routing", qos: .userInitiated)
    private var pipes = [String: Pipe]()
    private var failed = [String: String]()
    private var previous = [String: Route]()
    private var starts = 0, stalls = 0, stoppedIrregular = 0, stoppedGaps = 0
    private func retire(_ key:String) {
        guard let pipe = pipes.removeValue(forKey:key) else { return }
        let counts = pipe.counts
        stoppedIrregular += Int(counts.irregular)
        stoppedGaps += Int(counts.gaps)
        pipe.stop()
    }
    func diagnostics(_ report:@escaping (String) -> Void) {
        queue.async { [self] in
            var uneven = stoppedIrregular, gaps = stoppedGaps
            for pipe in pipes.values {
                let counts = pipe.counts
                uneven += Int(counts.irregular)
                gaps += Int(counts.gaps)
            }
            let result = "active=\(pipes.count) starts=\(starts) stalls=\(stalls) failures=\(failed.count) irregularBuffers=\(uneven) outputGaps=\(gaps)"
            DispatchQueue.main.async { report(result) }
        }
    }
    private var attempts = [String: Int]()
    private var retryAt = [String: Double]()
    // At most one pending snapshot while Core Audio creates a new device.
    // This lock is used by the control queues only, never by GainRender.
    private let lock = NSLock()
    private var pending: (routes:[String:Route], retry:Bool, report:([String:String]) -> Void)?
    private var scheduled = false
    private var closed = false
    func update(_ routes: [String: Route], retry: Bool = false,
                report: @escaping ([String: String]) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        pending = (routes,retry || pending?.retry == true,report)
        guard !scheduled else { return }
        scheduled = true
        queue.async { [self] in drain() }
    }
    private func drain() {
        while true {
            lock.lock()
            guard let (routes,retry,report) = pending else {
                scheduled = false
                lock.unlock()
                return
            }
            pending = nil
            lock.unlock()
            let now = ProcessInfo.processInfo.systemUptime
            for key in Set(previous.keys).union(routes.keys) {
                let unchanged = routes[key].map { next in previous[key]?.matches(next) == true } ?? false
                if !unchanged || retry {
                    failed[key] = nil
                    attempts[key] = nil
                    retryAt[key] = nil
                }
                if !unchanged { retire(key) }
            }
            previous = routes
            for (key, route) in routes {
                if let p = pipes[key] {
                    if p.valid {
                        if p.stable { attempts[key] = nil }
                        p.set(route.level)
                        continue
                    }
                    stalls += 1
                    retire(key)
                    if attempts[key, default:0] >= 3 {
                        failed[key] = Message.stream.text
                        continue
                    }
                }
                if failed[key] != nil {
                    guard let due = retryAt[key], now >= due else { continue }
                    failed[key] = nil
                    retryAt[key] = nil
                }
                let pipe = Pipe(route)
                attempts[key, default:0] += 1
                do { try pipe.start(); pipes[key] = pipe; starts += 1 }
                catch {
                    pipe.stop()
                    let reason = (error as? AudioFailure)?.message ?? error.localizedDescription
                    failed[key] = reason
                    // Never loop on a denied tap permission or on persistent hardware failures.
                    if (error as? AudioFailure)?.retryable != false, attempts[key, default:0] < 3 {
                        retryAt[key] = now + Double(attempts[key, default:1])
                    }
                }
            }
            let errors = failed
            DispatchQueue.main.async { report(errors) }
        }
    }
    func shutdown() {
        lock.lock()
        closed = true
        pending = nil
        lock.unlock()
        queue.sync { pipes.values.forEach { $0.stop() }; pipes.removeAll() }
    }
}

// Observe playback transitions even while the popover is closed. Core Audio
// delivers these on the main queue, never in the render callback.
@MainActor
final class AudioEvents {
    private struct Key: Hashable {
        let object: ID
        let selector: UInt32
        var scope: UInt32 = global
        var address: AudioObjectPropertyAddress { HAL.address(selector,scope) }
    }
    private var registered = Set<Key>()
    private let block: AudioObjectPropertyListenerBlock
    init(_ changed: @escaping @MainActor () -> Void) {
        block = { _,_ in
            DispatchQueue.main.async { changed() }
        }
    }
    func observe(_ clients: [ID], outputDevice: ID) {
        var next: Set<Key> = [
            Key(object:system,selector:kAudioHardwarePropertyDefaultOutputDevice),
            Key(object:system,selector:kAudioHardwarePropertyProcessObjectList)
        ]
        if outputDevice != 0 {
            next.insert(Key(object:outputDevice,selector:kAudioDevicePropertyNominalSampleRate))
            next.insert(Key(object:outputDevice,selector:kAudioDevicePropertyDeviceIsAlive))
        }
        for client in clients {
            next.insert(Key(object:client,selector:kAudioProcessPropertyIsRunningOutput))
        }
        reconcile(next)
    }
    func observeVolume(_ speaker:Speaker) {
        var next = Set<Key>()
        if let key = speaker.volumeKey {
            next.insert(Key(object:speaker.id,selector:key,scope:output))
        }
        if speaker.muted != nil {
            next.insert(Key(object:speaker.id,selector:kAudioDevicePropertyMute,scope:output))
        }
        reconcile(next)
    }
    func stop() { reconcile([]) }
    private func reconcile(_ next: Set<Key>) {
        for key in registered.subtracting(next) {
            var a = key.address
            AudioObjectRemovePropertyListenerBlock(key.object,&a,.main,block)
            registered.remove(key)
        }
        for key in next.subtracting(registered) {
            var a = key.address
            if AudioObjectAddPropertyListenerBlock(key.object,&a,.main,block) == noErr {
                registered.insert(key)
            }
        }
    }
}
