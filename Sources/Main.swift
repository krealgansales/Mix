import AppKit
import SwiftUI

@main @MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var item: NSStatusItem!
    private let pop = NSPopover()
    private var model: Mixer!
    private let shortcut = Shortcut()
    let quick = QuickVolume()
    func setQuick(_ enabled: Bool) {
        quick.dismiss()
        model.quickEnabled = enabled
        model.busyNumbers = shortcut.enableNumbers(enabled)
    }
    @discardableResult func selectApp(_ index:Int) -> Bool {
        guard model.quickEnabled, !model.busyNumbers.contains((index+1)%10) else { return false }
        quick.present(index,model:model,inPopover:pop.isShown)
        return true
    }
    private var shortcutEnabled = false
    private let slot = "MixVolume"
    private func createItem(reset: Bool = false) {
        if let old = item { NSStatusBar.system.removeStatusItem(old) }
        let key = "NSStatusItem Preferred Position " + slot
        // AppKit stores positions in points from the right. Seed only our own item.
        let prefs = UserDefaults.standard
        if reset || prefs.object(forKey:key) == nil {
            prefs.set(205.0,forKey:key)
        }
        item = NSStatusBar.system.statusItem(withLength:22)
        item.autosaveName = slot
        if let button = item.button {
            button.image = MixGlyph.template
            button.toolTip = shortcutEnabled ? "Mix  ⌃⌥M" : "Mix"
            button.target = self
            button.action = #selector(toggle)
        }
    }
    func moveRight() {
        pop.performClose(nil)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.3) {
            self.createItem(reset:true)
            DispatchQueue.main.async { self.show() }
        }
    }
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           let previous = NSRunningApplication.runningApplications(withBundleIdentifier:id)
            .first(where:{ $0.processIdentifier != getpid() && !$0.isTerminated }) {
            previous.activate(options:[])
            NSApp.terminate(nil)
            return
        }
        model = Mixer()
        shortcutEnabled = shortcut.install()
        setQuick(model.quickEnabled)
        createItem()
        pop.behavior = .transient
        pop.delegate = self
        let controller = NSHostingController(rootView:Panel(model:model,shortcutEnabled:shortcutEnabled))
        controller.sizingOptions = [.preferredContentSize]
        pop.contentViewController = controller
        pop.contentSize = controller.view.fittingSize
        DispatchQueue.main.async { self.show() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    @objc func toggle() {
        if pop.isShown { pop.performClose(nil) } else { show() }
    }
    func show() {
        quick.dismiss()
        guard let button = item?.button, !pop.isShown else { return }
        model.refresh()
        model.visible = true
        model.syncMusic()
        NSApp.activate()
        pop.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
        pop.contentViewController?.view.window?.makeKey()
    }
    func popoverDidClose(_ notification: Notification) {
        quick.dismiss()
        model.visible = false
        model.track(nil)
    }
    func applicationWillTerminate(_ notification: Notification) { quick.dismiss(); shortcut.stop(); model?.stop() }
}
