import SwiftUI
import AppKit

private func volumeIcon(_ value: Float) -> String {
    if value == 0 { return "speaker.slash.fill" }
    if value < 0.34 { return "speaker.wave.1.fill" }
    if value < 0.67 { return "speaker.wave.2.fill" }
    return "speaker.wave.3.fill"
}

struct VolumeBar: View {
    let name: String
    let level: Float
    var large = false
    let change: (Float) -> Void
    let tracking: (Bool) -> Void
    @State private var hovering = false
    @State private var held = false
    @FocusState private var focused: Bool
    var body: some View {
        GeometryReader { g in
            let dot: CGFloat = large ? 17 : 14
            let width = max(1, g.size.width - dot)
            let x = width * CGFloat(level)
            let height: CGFloat = large ? 8 : 5
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.13)).frame(height:height)
                Capsule().fill(Color.accentColor).frame(width: x + dot/2, height:height)
                Circle().fill(.white).overlay(Circle().strokeBorder(focused ? Color.accentColor.opacity(0.8) : Color.black.opacity(0.12),lineWidth:focused ? 1.25 : 0.6))
                    .shadow(color:.black.opacity(0.24),radius:1.6,y:0.7)
                    .frame(width:dot,height:dot)
                    .scaleEffect(held ? 1.18 : hovering ? 1.07 : 1)
                    .animation(.snappy(duration: 0.16),value:held)
                    .animation(.snappy(duration: 0.16),value:hovering)
                    .offset(x:x)
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .gesture(DragGesture(minimumDistance:0).onChanged { event in
                if !held { held = true; tracking(true) }
                change(Float(min(1,max(0,(event.location.x - dot/2)/width))))
            }.onEnded { _ in held = false; tracking(false) })
        }
        // Volume and arrow keys always increase towards the right.
        .environment(\.layoutDirection, .leftToRight)
        .frame(height:large ? 24 : 20)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.leftArrow) { change(Level(volume:level).stepped(up:false)); return .handled }
        .onKeyPress(.rightArrow) { change(Level(volume:level).stepped(up:true)); return .handled }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(Message.volume.forSource(name))
        .accessibilityValue(percent(level))
        .accessibilityAdjustableAction { direction in
            change(Level(volume:level).stepped(up:direction == .increment))
        }
        .onDisappear { if held { held = false; tracking(false) } }
    }
}

struct RoundButton: View {
    let icon: String
    let hint: String
    var on = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action:action) {
            Image(systemName:icon)
                .font(.system(size:14,weight:.medium))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(on ? Color.accentColor : Color.primary.opacity(0.74))
                .frame(width:30,height:30)
                .background(on ? Color.accentColor.opacity(0.14) : Color.primary.opacity(hover ? 0.1 : 0), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain).help(hint).accessibilityLabel(hint)
        .onHover { hover = $0 }
    }
}

struct ChannelView: View {
    @ObservedObject var model: Mixer
    let channel: Channel
    @State private var hover = false
    var body: some View {
        let c = channel
        let silent = c.level.effective == 0
        HStack(spacing:10) {
            Image(nsImage:c.icon).resizable().interpolation(.high).frame(width:36,height:36)
                .opacity(silent ? 0.58 : 1)
            VStack(spacing:1) {
                HStack(spacing:5) {
                    Text(c.name).help(c.name).font(.system(size:13,weight:.medium)).lineLimit(1).truncationMode(.tail)
                    if c.id == MusicEvents.id && model.connectingMusic {
                        ProgressView().controlSize(.small)
                    } else if c.id == MusicEvents.id && model.directMusic {
                        Image(systemName:model.musicProblem == nil ? "link" : "exclamationmark.triangle.fill")
                            .font(.system(size:11)).help("Apple Music ↔ Mix")
                    } else if let error = model.errors[c.id] {
                        Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange).help(error)
                    } else if c.active && !silent {
                        Image(systemName:"waveform").font(.system(size:11,weight:.semibold)).foregroundStyle(.tint)
                            .help(Message.playing.text)
                    }
                    Spacer(minLength:4)
                    Text(c.id == MusicEvents.id && model.waitingForMusic ? "…" : percent(c.level.effective))
                        .monospacedDigit().font(.system(size:12)).foregroundStyle(.secondary)
                }
                VolumeBar(name:c.name,level:c.level.effective,
                          change:{ model.edit(c.id,$0) },tracking:{ model.track($0 ? c.id : nil) })
            }
            RoundButton(icon:volumeIcon(c.level.effective),hint:(silent ? Message.unmute : Message.mute).forSource(c.name), on:silent) {
                model.edit(c.id)
            }
        }
        .disabled(c.id == MusicEvents.id && (model.connectingMusic || model.waitingForMusic))
        .padding(.horizontal,8).frame(height:58)
        .background(.primary.opacity(hover ? 0.06 : 0), in:RoundedRectangle(cornerRadius:14))
        .onHover { hover = $0 }
        .contextMenu {
            Button(silent ? Message.unmute.text : Message.mute.text) { model.edit(c.id) }
            Button(Message.reset.text) { model.edit(c.id,1) }
        }
    }
}

struct Panel: View {
    @ObservedObject var model: Mixer
    let shortcutEnabled: Bool
    private var sectionTitle: some View {
        Text(Message.apps.text).font(.system(size:13,weight:.semibold))
    }
    private var filter: some View {
        Picker(Message.apps.text, selection:$model.onlyActive) {
            Text(Message.all.text).tag(false)
            Text(Message.playing.text).tag(true)
        }.pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
    }
    @ViewBuilder private func recoveryButtons(_ error:String) -> some View {
        if error.hasPrefix(Message.access.text) {
            Button(Message.permission.text + "…") { settings("com.apple.preference.security?Privacy_ScreenCapture") }
        }
        Button(Message.retry.text) { model.apply(retry:true) }
    }
    private func settings(_ page: String) {
        if let url = URL(string:"x-apple.systempreferences:" + page) { NSWorkspace.shared.open(url) }
    }
    var body: some View {
        let device = model.devices
        let master = device.muted == true ? Float(0) : (device.volume ?? 1)
        let list = model.listed
        VStack(spacing:0) {
            HStack(spacing:7) {
                Image(nsImage: MixGlyph.template).renderingMode(.template).foregroundStyle(.primary).accessibilityHidden(true)
                Text("Mix").font(.system(size:20,weight:.semibold))
                Spacer()
                Menu {
                    Text((shortcutEnabled ? Message.open.text : Message.busy.text) + "    \u{2066}⌃⌥M\u{2069}")
                    Toggle(Message.volume.text + "    ⌥1–0  ↑↓", isOn:Binding(
                        get:{ model.quickEnabled },
                        set:{ (NSApp.delegate as? AppDelegate)?.setQuick($0) }))
                    if !model.busyNumbers.isEmpty {
                        Text(Message.busy.text + "  " + model.busyNumbers.map { "⌥" + String($0) }.joined(separator:" "))
                    }
                    if model.canLinkMusic || model.directMusic {
                        Toggle("Apple Music ↔ Mix", isOn:Binding(
                            get:{ model.directMusic },
                            set:{ model.setMusic($0) }))
                            .disabled(model.connectingMusic)
                    }
                    Button(Message.move.text) { (NSApp.delegate as? AppDelegate)?.moveRight() }
                    Divider()
                    Toggle(Message.remember.text,isOn:$model.remember)
                    Button(Message.resetAll.text) { model.reset() }.disabled(!model.hasLevels || model.connectingMusic)
                    Divider()
                    Button(Message.sound.text + "…") { settings("com.apple.Sound-Settings.extension") }
                    Button(Message.permission.text + "…") { settings("com.apple.preference.security?Privacy_ScreenCapture") }
                    Divider()
                    Button { model.copyDiagnostics() } label: { Label("Core Audio",systemImage:"doc.on.doc") }
                    Button(Message.quit.text) { NSApp.terminate(nil) }.keyboardShortcut("q")
                } label: {
                    Image(systemName:"ellipsis").font(.system(size:16,weight:.bold)).frame(width:30,height:30)
                        .background(.primary.opacity(0.07),in:Circle()).contentShape(Circle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(Message.options.text)
            }.padding(.horizontal,7).padding(.bottom,12)
            VStack(spacing:6) {
                HStack(spacing:8) {
                    Image(systemName:device.symbol).font(.system(size:16,weight:.medium)).foregroundStyle(.tint)
                    Text(device.name).help(device.name).font(.system(size:13,weight:.semibold)).lineLimit(1)
                    Spacer(minLength:0)
                    if device.volume != nil {
                        Text(percent(master)).font(.system(size:13,weight:.medium)).monospacedDigit()
                    }
                }
                if device.volume != nil {
                    HStack(spacing:7) {
                        RoundButton(icon: volumeIcon(master),hint:(master == 0 ? Message.unmute : Message.mute).forSource("Mac"),on:master == 0) { model.toggleMaster() }
                        VolumeBar(name:device.name,level:master,large:true,change:{model.master($0)},tracking:{model.track($0 ? "master" : nil)})
                    }
                } else {
                    Button(Message.sound.text + "…") { settings("com.apple.Sound-Settings.extension") }.buttonStyle(.link)
                        .frame(maxWidth:.infinity,alignment:.leading)
                }
            }.padding(.horizontal,15).padding(.vertical,12)
            .glassEffect(.regular,in: .rect(cornerRadius:20))
            ViewThatFits(in: .horizontal) {
                HStack {
                    sectionTitle.fixedSize()
                    Spacer()
                    filter
                }
                VStack(alignment:.leading, spacing:6) { sectionTitle; filter }
            }.padding(.horizontal,8).padding(.top,17).padding(.bottom,7)
            if list.isEmpty {
                VStack(spacing:6) {
                    Image(systemName:"waveform").font(.system(size:24))
                    Text(model.onlyActive ? Message.quiet.text : Message.empty.text).font(.headline)
                    Text(Message.play.text).font(.callout).foregroundStyle(.secondary)
                }.multilineTextAlignment(.center).fixedSize(horizontal:false, vertical:true).frame(minHeight:114)
            } else {
                ScrollView {
                    VStack(spacing:0) {
                        ForEach(list) { c in ChannelView(model:model, channel:c) }
                    }
                }.frame(height:CGFloat(min(5,list.count))*58)
                .scrollBounceBehavior(.basedOnSize)
            }
            if let code = model.musicProblem {
                VStack(alignment:.leading,spacing:4) {
                    Text("Apple Music · " + Message.volume.text + " (\(code))")
                    HStack {
                        Button("Apple Music…") { settings("com.apple.preference.security?Privacy_Automation") }
                        Button(Message.retry.text) { model.retryMusic() }
                    }.controlSize(.small)
                }.padding(10).background(.orange.opacity(0.12), in:RoundedRectangle(cornerRadius:12)).padding(.top,6)
            }
            if let app = model.channels.first(where:{ model.errors[$0.id] != nil }), let error = model.errors[app.id] {
                VStack(alignment:.leading,spacing:6) {
                    Text(app.name + " · " + error).font(.callout).fixedSize(horizontal:false,vertical:true)
                    ViewThatFits(in:.horizontal) {
                        HStack { recoveryButtons(error) }.fixedSize()
                        VStack(alignment:.leading) { recoveryButtons(error) }
                    }.controlSize(.small)
                }.padding(10).background(.orange.opacity(0.12), in:RoundedRectangle(cornerRadius:12)).padding(.top,6)
            }
        }
        .padding(14).frame(width:350)
        .fixedSize(horizontal:false, vertical:true)
    }
}
