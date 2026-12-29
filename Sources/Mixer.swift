import AppKit
import SwiftUI
import CoreAudio

struct Level: Codable, Equatable {
    var volume: Float = 1
    var muted = false
    var effective: Float { muted ? 0 : volume }
    func stepped(up:Bool) -> Float {
        min(100,max(0,(effective*100).rounded() + (up ? 5 : -5))) / 100
    }
    static func rounded(_ value: Float) -> Float {
        (min(1, max(0, value)) * 100).rounded() / 100
    }
    mutating func set(_ value: Float) {
        let v = Self.rounded(value)
        if v == 0 { muted = true; return }
        volume = v
        muted = false
    }
    mutating func toggle() {
        if volume == 0 { volume = 0.05; muted = false }
        else { muted.toggle() }
    }
}

// Relative shortcuts pressed while Music replies must use the newest source
// level. Keep their order so that clamping at zero and 100 remains correct.
struct MusicSteps {
    private var pending = [Bool]()
    mutating func add(up:Bool) {
        if pending.count < 64 { pending.append(up) }
    }
    mutating func take(from level:Level) -> Level {
        var result = level
        for up in pending { result.set(result.stepped(up:up)) }
        pending.removeAll(keepingCapacity:true)
        return result
    }
}

struct Channel: Identifiable {
    let id: String
    let name: String
    let icon: NSImage
    var objects = [AudioObjectID]()
    var active = false
    var level = Level()
    mutating func include(_ p: Playback) {
        guard p.active else { return }
        objects += p.processes
        active = true
    }
    func route(_ device: AudioObjectID) -> Route? {
        guard device != 0, active, !objects.isEmpty, level.effective < 1 else { return nil }
        return Route(ids: objects.sorted(), device: device, level: level.effective)
    }
}

func owner(_ bundle: String, among apps: [String]) -> String? {
    if apps.contains(bundle) { return bundle }
    if bundle.hasPrefix("com.apple.WebKit.") && apps.contains("com.apple.Safari") {
        return "com.apple.Safari"
    }
    return apps.filter { bundle.hasPrefix($0 + ".") }.max { $0.count < $1.count }
}

struct MasterHistory {
    private var last = [String:Float]()
    mutating func record(_ value:Float?, for uid:String?) {
        if let uid, let value, value > 0, value <= 1 { last[uid] = value }
    }
    func restore(_ uid:String?) -> Float { uid.flatMap { last[$0] } ?? 0.05 }
}

@MainActor
final class Mixer: ObservableObject {
    @Published var devices = Speaker(0)
    @Published var channels = [Channel]()
    @Published var errors = [String:String]()
    @Published var onlyActive = UserDefaults.standard.bool(forKey: "onlyActive") {
        didSet { UserDefaults.standard.set(onlyActive, forKey: "onlyActive") }
    }
    @Published var remember = UserDefaults.standard.object(forKey: "remember") as? Bool ?? true {
        didSet { UserDefaults.standard.set(remember, forKey:"remember"); persist() }
    }
    private var levels = [String: Level]()
    private var sticky = [String: Channel]()
    private var icons = [String:NSImage]()
    private var timer: Timer?
    private let router = Router()
    private var outputRate: Double = 0
    private var monitoringRoutes = false
    private var continuity = RouteContinuity()
    private var clients: Set<ID>?
    private var routeCheckPending = false
    private var masters = MasterHistory()
    private var dragging: String?
    private var refreshCount = 0
    private var pending = false
    private var stopped = false
    // Hardware-key changes update only the master readout and its restore level.
    // They never touch playback discovery or route reconciliation.
    private lazy var volumeEvents = AudioEvents { [weak self] in
        guard let self, !self.stopped, self.dragging != "master" else { return }
        let id = self.devices.id
        guard id != 0, id == HAL.device else { return }
        var snapshot = self.devices
        if let key = snapshot.volumeKey, let v = HAL.read(id,key,Float(0),output), v.isFinite {
            snapshot.volume = min(1,max(0,v))
            self.masters.record(snapshot.volume,for:snapshot.uid)
        }
        if snapshot.muted != nil, let mute = HAL.read(id,kAudioDevicePropertyMute,UInt32(0),output) {
            snapshot.muted = mute != 0
        }
        if self.devices != snapshot { self.devices = snapshot }
    }
    private lazy var events = AudioEvents { [weak self] in
        guard let self, !self.pending, !self.stopped else { return }
        self.pending = true
        DispatchQueue.main.asyncAfter(deadline:.now()+0.02) { [weak self] in
            self?.pending = false
            self?.refresh()
        }
    }
    var visible = false
    var quickVisible = false
    var listed: [Channel] { channels.filter { !onlyActive || $0.active } }
    @Published var busyNumbers = [Int]()
    @Published var quickEnabled = UserDefaults.standard.object(forKey:"quickEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(quickEnabled,forKey:"quickEnabled") }
    }
    var hasLevels: Bool { !levels.isEmpty }

    @Published private(set) var directMusic = UserDefaults.standard.bool(forKey:"directMusic")
    @Published private(set) var connectingMusic = false
    @Published private(set) var musicProblem:Int?
    private var musicPID:pid_t?
    private var musicLevel:Level?
    private var musicBusy = false
    private var musicPending:Int?
    private var musicGeneration = 0
    @Published private(set) var waitingForMusic = false
    private var musicSteps = MusicSteps()
    private var readingMusic = false

    var canLinkMusic:Bool { musicPID != nil }
    func syncMusic() {
        guard directMusic, musicPID != nil, musicProblem == nil else { return }
        if !musicBusy || readingMusic { waitingForMusic = true }
        requestMusic(.read)
    }
    func setMusic(_ enable:Bool) {
        guard !connectingMusic else { return }
        musicProblem = nil
        if enable {
            guard let pid = musicPID, NSRunningApplication(processIdentifier:pid)?.bundleIdentifier == MusicEvents.id else {
                refresh()
                return
            }
            connectingMusic = true
            requestMusic(.connect(levels[MusicEvents.id]?.effective ?? 1))
        } else {
            invalidateMusic()
            directMusic = false
            UserDefaults.standard.set(false,forKey:"directMusic")
            // Leave the player's own control where the user last set it.
            if let i = channels.firstIndex(where:{ $0.id == MusicEvents.id }) {
                channels[i].level = Level()
            }
            apply()
        }
    }
    private func invalidateMusic() {
        musicGeneration += 1
        readingMusic = false
        waitingForMusic = false
        musicSteps = MusicSteps()
        musicBusy = false
        musicPending = nil
        musicLevel = nil
        musicProblem = nil
        connectingMusic = false
    }
    func retryMusic() {
        if directMusic { musicProblem = nil; syncMusic() }
        else { setMusic(true) }
    }
    private func requestMusic(_ command:MusicCommand) {
        guard let pid = musicPID, !stopped else { return }
        guard NSRunningApplication(processIdentifier:pid)?.bundleIdentifier == MusicEvents.id else {
            invalidateMusic()
            return
        }
        if musicBusy {
            if case .write(let v) = command { musicPending = v }
            return
        }
        readingMusic = command == .read
        if readingMusic && musicLevel == nil { waitingForMusic = true }
        let generation = musicGeneration
        musicBusy = true
        MusicEvents.queue.async { [weak self] in
            let result = Result { try MusicEvents.run(command,pid:pid) }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.stopped, generation == self.musicGeneration else { return }
                self.musicBusy = false
                self.readingMusic = false
                if self.waitingForMusic { self.waitingForMusic = false }
                if self.connectingMusic { self.connectingMusic = false }
                guard NSRunningApplication(processIdentifier:pid)?.bundleIdentifier == MusicEvents.id else {
                    self.invalidateMusic()
                    self.refresh()
                    return
                }
                switch result {
                case .failure(let error):
                    self.musicPending = nil
                    self.musicSteps = MusicSteps()
                    self.musicProblem = (error as NSError).code
                    if let old = self.musicLevel, let i = self.channels.firstIndex(where:{ $0.id == MusicEvents.id }) {
                        self.channels[i].level = old
                    }
                case .success(let value):
                    if case .connect = command {
                        self.directMusic = true
                        self.levels[MusicEvents.id] = nil
                        self.persist()
                        UserDefaults.standard.set(true,forKey:"directMusic")
                        self.apply()
                    }
                    var actual = self.musicLevel ?? Level(volume:0.05)
                    actual.set(Float(value)/100)
                    self.musicLevel = actual
                    if let next = self.musicPending {
                        self.musicPending = nil
                        self.requestMusic(.write(next))
                    } else {
                        let desired = self.musicSteps.take(from:actual)
                        if let i = self.channels.firstIndex(where:{ $0.id == MusicEvents.id }),
                           self.channels[i].level != desired {
                            self.channels[i].level = desired
                        }
                        if desired.effective != actual.effective {
                            self.requestMusic(.write(Int((desired.effective*100).rounded())))
                        }
                    }
                }
            }
        }
    }

    init() {
        if remember, let data = UserDefaults.standard.data(forKey:"levels"),
           let old = try? JSONDecoder().decode([String:Level].self, from:data) {
            for (key, saved) in old where !key.hasPrefix("pid-") && (0...1).contains(saved.volume) {
                let v = Level.rounded(saved.volume)
                let value = Level(volume:v, muted:saved.muted || v == 0)
                if value != Level() { levels[key] = value }
            }
        }
        if directMusic { levels[MusicEvents.id] = nil }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.65, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refreshCount += 1
                if self.visible || self.quickVisible || (!self.levels.isEmpty && self.refreshCount % 3 == 0) || self.refreshCount % 15 == 0 {
                    self.refresh()
                } else if self.monitoringRoutes {
                    // Poll the render counters without enumerating all apps and devices.
                    self.apply()
                }
            }
        }
        timer?.tolerance = 0.15
    }

    private func persist() {
        if remember { UserDefaults.standard.set(try? JSONEncoder().encode(levels.filter { !$0.key.hasPrefix("pid-") }), forKey:"levels") }
        else { UserDefaults.standard.removeObject(forKey:"levels") }
    }

    func refresh() {
        guard !stopped else { return }
        guard let id = HAL.read(system,kAudioHardwarePropertyDefaultOutputDevice,ID(0)) else {
            // A failed property read is not a request to tear down a working tap.
            return
        }
        let dead = id != 0 && HAL.read(id,kAudioDevicePropertyDeviceIsAlive,UInt32(0)) == 0
        let current = Speaker(dead ? 0 : id)
        if dragging != nil && devices.id == current.id { apply(); return }
        let rate = current.id == 0 ? nil : HAL.read(current.id,kAudioDevicePropertyNominalSampleRate,Double(0))
        outputRate = RouteContinuity.rate(rate, previous:outputRate, sameDevice:devices.id == current.id)
        masters.record(current.volume, for:current.uid)
        if devices != current { devices = current }
        volumeEvents.observeVolume(current)
        let snapshot = HAL.readIDs(system, kAudioHardwarePropertyProcessObjectList)
        clients = snapshot.map { Set($0) }
        events.observe(snapshot ?? [],outputDevice:current.id)
        let processes = Playback.scan(device:current.id,clients:snapshot ?? [])
        let workspace = NSWorkspace.shared
        var rows = [String:Channel]()
        func row(_ key: String, _ app: NSRunningApplication?, _ url: URL?, _ title: String?) -> Channel {
            let name = title ?? url.map { FileManager.default.displayName(atPath:$0.path) } ?? key
            let icon = icons[key] ?? app?.icon ?? url.map { workspace.icon(forFile: $0.path) } ?? NSImage(systemSymbolName:"app.fill", accessibilityDescription:nil)!
            icons[key] = icon
            return Channel(id:key, name:name.replacingOccurrences(of:".app", with:""), icon:icon, level:levels[key] ?? Level())
        }
        var player:pid_t?
        for app in workspace.runningApplications where app.activationPolicy == .regular && !app.isTerminated {
            guard let key = app.bundleIdentifier, key != Bundle.main.bundleIdentifier,
                  key != "com.apple.finder" else { continue }
            rows[key] = row(key, app, app.bundleURL, app.localizedName)
            if key == MusicEvents.id { player = app.processIdentifier }
        }
        let keys = Array(rows.keys)
        var liveHelpers = [String:Channel]()
        for p in processes {
            let client = NSRunningApplication(processIdentifier: p.pid)
            let bundle = p.bundle.isEmpty ? client?.bundleIdentifier ?? "" : p.bundle
            if bundle == Bundle.main.bundleIdentifier || bundle == "com.apple.audio.coreaudiod" { continue }
            var key = owner(bundle, among:keys)
            if key == nil, let path = client?.executableURL?.path,
               let range = path.range(of:".app/") {
                let url = URL(fileURLWithPath:String(path[..<range.upperBound]))
                if let b = Bundle(url:url)?.bundleIdentifier, rows[b] != nil { key = b }
            }
            if key == nil {
                let fallback = bundle.isEmpty ? "pid-\(p.pid)" : bundle
                guard p.active || sticky[fallback] != nil || levels[fallback] != nil else { continue }
                if rows[fallback] == nil {
                    let url = client?.bundleURL ?? workspace.urlForApplication(withBundleIdentifier: bundle)
                    let label = client?.localizedName ?? (url == nil ? bundle.split(separator:".").last.map(String.init) : nil)
                    guard url != nil || client?.activationPolicy == .regular || !bundle.hasPrefix("com.apple.") else { continue }
                    rows[fallback] = row(fallback, client, url, label ?? (url == nil ? "PID \(p.pid)" : nil))
                }
                key = fallback
                liveHelpers[fallback] = rows[fallback]
            }
            if let key {
                rows[key]?.include(p)
            }
        }
        if player != musicPID { invalidateMusic(); musicPID = player }
        if directMusic, player != nil {
            if musicBusy, let editing = channels.first(where:{ $0.id == MusicEvents.id }) {
                rows[MusicEvents.id]?.level = editing.level
            } else if let musicLevel {
                rows[MusicEvents.id]?.level = musicLevel
            }
            if musicProblem == nil && (self.visible || quickVisible || musicLevel == nil) { requestMusic(.read) }
        }
        sticky = liveHelpers
        if snapshot != nil {
            for id in levels.keys where id.hasPrefix("pid-") && rows[id] == nil { levels[id] = nil }
        }
        let oldOrder = Dictionary(uniqueKeysWithValues: channels.enumerated().map { ($1.id, $0) })
        let visible = self.visible || quickVisible
        let list = rows.values.sorted { a,b in
            if visible, let x = oldOrder[a.id], let y = oldOrder[b.id] { return x < y }
            if visible, oldOrder[a.id] != nil { return true }
            if visible, oldOrder[b.id] != nil { return false }
            if a.active != b.active { return a.active }
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
        if list.count != channels.count || zip(list,channels).contains(where: {
            $0.id != $1.id || $0.objects != $1.objects || $0.active != $1.active || $0.level != $1.level || $0.name != $1.name
        }) { channels = list }
        apply()
    }

    func apply(retry: Bool = false) {
        var routes = [String:Route]()
        for c in channels {
            if directMusic && c.id == MusicEvents.id { continue }
            guard var route = c.route(devices.id) else { continue }
            route.sampleRate = outputRate
            routes[c.id] = route
        }
        routes = continuity.resolve(routes, device:devices.id, levels:levels, clients:clients,
                                    now:ProcessInfo.processInfo.systemUptime)
        if continuity.waiting && !routeCheckPending {
            routeCheckPending = true
            DispatchQueue.main.asyncAfter(deadline:.now()+0.28) { [weak self] in
                self?.routeCheckPending = false
                self?.refresh()
            }
        }
        monitoringRoutes = !routes.isEmpty
        router.update(routes, retry: retry) { [weak self] failures in
            if self?.errors != failures { self?.errors = failures }
        }
    }

    func step(_ channel:Channel, up:Bool) {
        if channel.id == MusicEvents.id && directMusic && waitingForMusic {
            musicSteps.add(up:up)
            return
        }
        edit(channel.id,channel.level.stepped(up:up))
    }
    func edit(_ id: String, _ value: Float? = nil) {
        guard let i = channels.firstIndex(where:{ $0.id == id }) else { return }
        if id == MusicEvents.id && (connectingMusic || waitingForMusic) { return }
        var level = channels[i].level
        if let value { level.set(value) } else { level.toggle() }
        guard channels[i].level != level else { return }
        if id == MusicEvents.id && directMusic {
            guard musicLevel != nil, musicProblem == nil, musicPID != nil else { return }
            channels[i].level = level
            requestMusic(.write(Int((level.effective * 100).rounded())))
            return
        }
        channels[i].level = level
        levels[id] = level == Level() ? nil : level
        if dragging == nil { persist() }
        apply()
    }
    func reset() {
        guard !connectingMusic else { return }
        levels.removeAll()
        persist()
        for i in channels.indices {
            if directMusic && channels[i].id == MusicEvents.id { continue }
            channels[i].level = Level()
        }
        apply()
    }
    func track(_ id: String?) {
        dragging = id
        if id == nil { persist(); refresh() }
    }
    func master(_ value: Float) {
        let v = min(1, max(0, value))
        guard let key = devices.volumeKey, HAL.device == devices.id,
              HAL.write(devices.id,key,v) else { return }
        devices.volume = v
        masters.record(v,for:devices.uid)
        if v > 0, devices.muted != nil,
           HAL.read(devices.id,kAudioDevicePropertyMute,UInt32(0),output) == 1,
           HAL.write(devices.id,kAudioDevicePropertyMute,UInt32(0)) {
            devices.muted = false
        }
    }
    func toggleMaster() {
        let current = Speaker()
        guard current.id != 0, current.id == devices.id else { refresh(); return }
        devices = current
        masters.record(current.volume,for:current.uid)
        if devices.volume == 0 { master(masters.restore(current.uid)); return }
        if let muted = devices.muted {
            if HAL.write(devices.id,kAudioDevicePropertyMute,UInt32(muted ? 0 : 1)) { devices.muted = !muted }
        } else if devices.volume != nil {
            master(0)
        }
    }
    func copyDiagnostics() {
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "?"
        let header = "Mix \(version) • Core Audio • \(outputRate) Hz • directMusic=\(directMusic)"
        router.diagnostics { counts in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(header + "\n" + counts,forType:.string)
        }
    }
    func stop() { stopped = true; volumeEvents.stop(); events.stop(); timer?.invalidate(); persist(); router.shutdown() }
}
