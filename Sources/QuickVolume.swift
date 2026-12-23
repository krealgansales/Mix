import AppKit
import Carbon.HIToolbox
import SwiftUI

private final class QuickPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct QuickView: View {
    @ObservedObject var model: Mixer
    let order: [String]
    let id: String
    let rowHeight: CGFloat

    private func row(_ app: Channel, slot: Int) -> some View {
        let active = app.id == id
        let volume = app.level.effective
        return HStack(spacing:10) {
            Text(String((slot+1)%10))
                .font(.system(size:12, weight:.semibold, design:.rounded))
                .foregroundStyle(active ? Color.white : Color.secondary)
                .frame(width:22,height:22)
                .background(active ? Color.accentColor : Color.primary.opacity(0.08),
                            in:RoundedRectangle(cornerRadius:6))
            Image(nsImage:app.icon).resizable().interpolation(.high)
                .frame(width:min(31,rowHeight-4),height:min(31,rowHeight-4))
            VStack(spacing:4) {
                HStack(spacing:5) {
                    Text(app.name).font(.system(size:13,weight:active ? .semibold : .medium))
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength:2)
                    if model.errors[app.id] != nil {
                        Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                    } else if volume == 0 {
                        Image(systemName:"speaker.slash.fill").foregroundStyle(.secondary)
                    }
                    Text(percent(volume)).monospacedDigit()
                        .foregroundStyle(active ? Color.primary : Color.secondary)
                }.font(.system(size:12,weight:.medium))
                GeometryReader { geo in
                    Capsule().fill(.primary.opacity(0.10))
                    Capsule().fill(active ? Color.accentColor : Color.secondary.opacity(0.55))
                        .frame(width:geo.size.width*CGFloat(volume))
                        .animation(.easeOut(duration:0.1),value:volume)
                }.frame(height:4).environment(\.layoutDirection,.leftToRight)
            }
        }
        .padding(.horizontal,10).frame(height:rowHeight)
        .background(Color.accentColor.opacity(active ? 0.15 : 0),in:RoundedRectangle(cornerRadius:12))
        .accessibilityElement(children:.combine)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:6) {
                Image(nsImage:MixGlyph.template).renderingMode(.template)
                Text("Mix").font(.system(size:15,weight:.semibold))
                Spacer()
                Text("↑ ↓").font(.system(size:13,weight:.medium)).foregroundStyle(.secondary)
            }.padding(.horizontal,11).frame(height:34)
            if order.isEmpty {
                Text(model.onlyActive ? Message.quiet.text : Message.empty.text)
                    .lineLimit(2).frame(height:rowHeight)
            }
            ForEach(order.indices,id: \.self) { i in
                if let app = model.channels.first(where: { $0.id == order[i] }) {
                    row(app,slot:i)
                }
            }
            Spacer(minLength:0)
        }
        .padding(9).frame(width:310,height:52+CGFloat(max(1,order.count))*rowHeight)
        .glassEffect(.regular,in:.rect(cornerRadius:22)).padding(5)
    }
}

@MainActor
final class QuickVolume: NSObject, NSWindowDelegate {
    private var panel: QuickPanel?
    private weak var mixer: Mixer?
    private var selected: String?
    private var releaseCheck: Timer?
    private var rowHeight: CGFloat = 44
    private var order = [String]()
    func present(_ index:Int, model:Mixer, inPopover:Bool) {
        if panel == nil {
            model.refresh()
            order = model.listed.prefix(10).map(\.id)
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            let frame = screen?.visibleFrame ?? NSRect(x:0,y:0,width:1024,height:768)
            let count = CGFloat(max(1,order.count))
            rowHeight = min(44,max(28,floor((frame.height-86)/count)))
            let size = NSSize(width:320,height:62+count*rowHeight)
            let window = QuickPanel(contentRect:NSRect(origin:.zero,size:size),
                styleMask:[.borderless,.nonactivatingPanel], backing:.buffered,defer:false)
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = true
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
            window.level = .popUpMenu
            window.delegate = self
            window.ignoresMouseEvents = true
            window.setFrameTopLeftPoint(NSPoint(x:frame.maxX-size.width-9,y:frame.maxY-6))
            panel = window
            mixer = model
            model.quickVisible = true
        }
        guard let panel else { return }
        guard order.indices.contains(index) else {
            // An unused shortcut still opens the list so the user can choose a slot.
            show("",model,panel,inPopover)
            return
        }
        let id = order[index]
        guard model.channels.contains(where:{$0.id == id}) else { dismiss(); return }
        show(id,model,panel,inPopover)
    }
    private func show(_ id:String,_ model:Mixer,_ window:QuickPanel,_ inPopover:Bool) {
        selected = id
        window.contentView = NSHostingView(rootView:QuickView(model:model,order:order,id:id,rowHeight:rowHeight))
        if inPopover { window.orderFrontRegardless() }
        else { window.makeKeyAndOrderFront(nil) }
        // The global shortcut can arrive before the panel becomes key.
        // Check the aggregate modifier state only while the panel is visible.
        if releaseCheck == nil {
            let timer = Timer(timeInterval:0.035,repeats:true) { [weak self] _ in
                MainActor.assumeIsolated { self?.modifiersChanged(NSEvent.modifierFlags) }
            }
            releaseCheck = timer
            RunLoop.main.add(timer,forMode:.common)
        }
    }
    func modifiersChanged(_ flags:NSEvent.ModifierFlags) {
        if panel != nil && !flags.contains(.option) { dismiss() }
    }
    func handle(_ e:NSEvent) -> Bool {
        guard let panel, let model=mixer, let id=selected,
              panel.isKeyWindow || model.visible else { return false }
        let code=Int(e.keyCode)
        let flags=e.modifierFlags.intersection([.command,.option,.control,.shift])
        guard flags == .option else { dismiss(); return false }
        if code == kVK_Escape { dismiss(); return true }
        if let i=Shortcut.digits.firstIndex(of:code) {
            present(i,model:model,inPopover:model.visible)
            return true
        }
        guard code == kVK_UpArrow || code == kVK_DownArrow else { dismiss(); return false }
        guard let channel=model.channels.first(where:{$0.id==id}) else { dismiss(); return true }
        model.edit(id,channel.level.stepped(up:code == kVK_UpArrow))
        return true
    }
    func windowDidResignKey(_ notification: Notification) {
        if notification.object as? NSWindow === panel { dismiss() }
    }
    func dismiss() {
        releaseCheck?.invalidate()
        releaseCheck=nil
        selected=nil
        mixer?.quickVisible=false
        let old=panel
        panel=nil
        old?.delegate=nil
        old?.orderOut(nil)
    }
}
