import AppKit
@main struct Checks {
    static func main() throws {
        var watch = StreamWatch(lastProgress:0)
        assert(watch.healthy(0,at:2.9))
        assert(!watch.healthy(0,at:3.1))
        assert(watch.healthy(23,at:4))
        assert(watch.healthy(23,at:4.7))
        assert(!watch.healthy(23,at:5.3))
        assert(watch.healthy(24,at:5.4))
        let original = Route(ids:[3],device:8,level:0.4,sampleRate:48000)
        var changed = original
        changed.level = 0.2
        assert(original.matches(changed))
        changed.sampleRate = 24000
        assert(!original.matches(changed))
        var a = Level()
        assert(a.effective == 1)
        assert(a.stepped(up:true) == 1)
        assert(a.stepped(up:false) == 0.95)
        a.set(0.03)
        assert(a.stepped(up:false) == 0)
        assert(a.stepped(up:true) == 0.08)
        a.toggle()
        assert(a.stepped(up:true) == 0.05)
        a.set(0.35)
        a.toggle()
        assert(a.effective == 0)
        a.toggle()
        assert(a.effective == 0.35)
        a.set(0)
        a.toggle()
        assert(a.effective == 1)
        a.set(1.7)
        assert(a.volume == 1)
        a.set(0.15)
        let data = try JSONEncoder().encode(["test":a])
        let old = try JSONDecoder().decode([String:Level].self,from:data)
        assert(old["test"] == a)
        let ids = ["com.google.Chrome","com.apple.Safari","com.example","com.example.app"]
        assert(owner("com.google.Chrome.helper", among:ids) == "com.google.Chrome")
        assert(owner("com.example.app.helper", among:ids) == "com.example.app")
        assert(owner("com.apple.WebKit.GPU", among:ids) == "com.apple.Safari")
        assert(owner("com.google.ChromeBeta", among:ids) == nil)
        var row = Channel(id:"a", name:"A", icon:NSImage(size:NSSize(width:8,height:8)),objects:[50,40],active:true)
        assert(row.route(3) == nil)
        row.level = a
        assert(row.route(3) == Route(ids:[40,50],device:3,level:0.15))
        row.level.toggle()
        assert(row.route(3)?.level == 0)
        row.active = false
        assert(row.route(3) == nil)
        print("PASS: level restoration, mute, preferences, browser grouping and routing")
    }
}
