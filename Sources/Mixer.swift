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
    mutating func set(_ value: Float) {
        volume = min(1, max(0, value))
        muted = false
    }
    mutating func toggle() {
        if volume == 0 { volume = 1; muted = false }
        else { muted.toggle() }
    }
}

struct Channel: Identifiable {
    let id: String
    let name: String
    let icon: NSImage
    var objects = [AudioObjectID]()
    var active = false
    var level = Level()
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
    private var lastMaster: Float = 0.3
    private var dragging: String?
    private var refreshCount = 0
    private var pending = false
    private var stopped = false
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

    init() {
        if remember, let data = UserDefaults.standard.data(forKey:"levels"),
           let old = try? JSONDecoder().decode([String:Level].self, from:data) {
            levels = old.filter { (0...1).contains($0.value.volume) }
        }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.65, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refreshCount += 1
                if self.visible || self.quickVisible || self.monitoringRoutes || (!self.levels.isEmpty && self.refreshCount % 3 == 0) || self.refreshCount % 15 == 0 { self.refresh() }
            }
        }
        timer?.tolerance = 0.15
    }

    private func persist() {
        if remember { UserDefaults.standard.set(try? JSONEncoder().encode(levels), forKey:"levels") }
        else { UserDefaults.standard.removeObject(forKey:"levels") }
    }

    func refresh() {
        guard !stopped, dragging == nil else { return }
        let current = Speaker()
        if devices.id != current.id { lastMaster = 0.3 }
        if devices != current { devices = current }
        let clients = HAL.ids(system, kAudioHardwarePropertyProcessObjectList)
        events.observe(clients,outputDevice:current.id)
        if let rate = HAL.read(current.id,kAudioDevicePropertyNominalSampleRate,Double(0)), rate > 0 {
            outputRate = rate
        } else { outputRate = 0 }
        let processes = Playback.scan(device:current.id,clients:clients)
        let workspace = NSWorkspace.shared
        var rows = [String:Channel]()
        func row(_ key: String, _ app: NSRunningApplication?, _ url: URL?, _ title: String?) -> Channel {
            let name = title ?? url.map { FileManager.default.displayName(atPath:$0.path) } ?? key
            let icon = icons[key] ?? app?.icon ?? url.map { workspace.icon(forFile: $0.path) } ?? NSImage(systemSymbolName:"app.fill", accessibilityDescription:nil)!
            icons[key] = icon
            return Channel(id:key, name:name.replacingOccurrences(of:".app", with:""), icon:icon, level:levels[key] ?? Level())
        }
        for app in workspace.runningApplications where app.activationPolicy == .regular && !app.isTerminated {
            guard let key = app.bundleIdentifier, key != Bundle.main.bundleIdentifier,
                  key != "com.apple.finder" else { continue }
            rows[key] = row(key, app, app.bundleURL, app.localizedName)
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
                rows[key]?.objects += p.processes
                if p.active { rows[key]?.active = true }
            }
        }
        sticky = liveHelpers
        let oldOrder = Dictionary(uniqueKeysWithValues: channels.enumerated().map { ($1.id, $0) })
        let visible = self.visible || quickVisible
        let list = rows.values.sorted { a,b in
            if visible, let x = oldOrder[a.id], let y = oldOrder[b.id] { return x < y }
            if visible, oldOrder[a.id] != nil { return true }
            if visible, oldOrder[b.id] != nil { return false }
            if a.active != b.active { return a.active }
            if (a.level != Level()) != (b.level != Level()) { return a.level != Level() }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        if list.count != channels.count || zip(list,channels).contains(where: {
            $0.id != $1.id || $0.objects != $1.objects || $0.active != $1.active || $0.level != $1.level || $0.name != $1.name
        }) { channels = list }
        apply()
    }

    func apply(retry: Bool = false) {
        var routes = [String:Route]()
        for c in channels {
            guard var route = c.route(devices.id) else { continue }
            route.sampleRate = outputRate
            routes[c.id] = route
        }
        monitoringRoutes = !routes.isEmpty
        router.update(routes, retry: retry) { [weak self] failures in
            if self?.errors != failures { self?.errors = failures }
        }
    }

    func edit(_ id: String, _ value: Float? = nil) {
        guard let i = channels.firstIndex(where:{ $0.id == id }) else { return }
        var level = channels[i].level
        if let value { level.set(value) } else { level.toggle() }
        channels[i].level = level
        levels[id] = level == Level() ? nil : level
        if dragging == nil { persist() }
        apply()
    }
    func reset() {
        levels.removeAll()
        persist()
        for i in channels.indices { channels[i].level = Level() }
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
        if v > 0 { lastMaster = v }
        if devices.muted == true && v > 0 && HAL.write(devices.id,kAudioDevicePropertyMute,UInt32(0)) {
            devices.muted = false
        }
    }
    func toggleMaster() {
        guard HAL.device == devices.id else { return }
        if devices.volume == 0 { master(lastMaster); return }
        if let muted = devices.muted {
            if HAL.write(devices.id,kAudioDevicePropertyMute,UInt32(muted ? 0 : 1)) { devices.muted = !muted }
        } else if let v = devices.volume {
            if v > 0 { lastMaster = v }
            master(0)
        }
    }
    func stop() { stopped = true; events.stop(); timer?.invalidate(); persist(); router.shutdown() }
}
