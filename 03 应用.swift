import AppKit
import SwiftUI
import Combine
import IOKit
import Darwin

final class DesktopPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: DesktopPanel!
    var store: StudyStore!
    var glassOpacity: AnyCancellable?
    var heartbeat: Timer?
    var lockFD: Int32 = -1
    var rootPower: io_service_t = 0
    var previousBeat = Date()
    var lastUptime = mach_absolute_time()
    var timebase = mach_timebase_info_data_t()
    var lidWasClosed = false
    let title = "桌面学习计时"

    func applicationDidFinishLaunching(_ notification: Notification) {
        let directory = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("桌面学习计时",isDirectory:true)
        do { try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true) }
        catch { NSLog("无法创建学习记录目录：%@",error.localizedDescription);NSApp.terminate(nil);return }
        lockFD = open(directory.appendingPathComponent("运行锁").path,O_CREAT|O_RDWR,0o600)
        guard lockFD >= 0, flock(lockFD,LOCK_EX|LOCK_NB) == 0 else { NSApp.terminate(nil);return }
        store = StudyStore(file:directory.appendingPathComponent("学习记录.json"))
        let screen = NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == CGMainDisplayID() }) ?? NSScreen.screens[0]
        let frame = screen.visibleFrame
        let h = min(720,frame.height-24)
        let w = min(422,frame.width-24)
        window = DesktopPanel(contentRect:NSRect(x:frame.maxX-w-16,y:frame.maxY-h-18,width:w,height:h),
                              styleMask:[.borderless,.nonactivatingPanel,.resizable],backing:.buffered,defer:false)
        window.title=title
        window.isOpaque=false
        window.backgroundColor = .clear
        window.hasShadow=true
        window.isFloatingPanel=false
        window.hidesOnDeactivate=false
        window.isReleasedWhenClosed=false
        window.isMovableByWindowBackground=true
        window.minSize=NSSize(width:360,height:470)
        window.level=NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow))+1)
        window.collectionBehavior=[.canJoinAllSpaces,.stationary,.ignoresCycle,.fullScreenNone]
        let container = NSView(frame: NSRect(origin: .zero, size: window.frame.size))
        let glass = NSVisualEffectView(frame: container.bounds)
        glass.blendingMode = .behindWindow
        glass.material = .popover
        glass.appearance = NSAppearance(named: .aqua)
        glass.state = .active
        let mask = NSImage(size: NSSize(width: 34, height: 34), flipped: false) { rect in
            NSColor.white.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 16, yRadius: 16).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        mask.resizingMode = .stretch
        glass.maskImage = mask
        glass.autoresizingMask = [.width, .height]
        container.addSubview(glass)
        let panel = NSHostingView(rootView: PanelView(store: store))
        panel.frame = container.bounds
        panel.autoresizingMask = [.width, .height]
        container.addSubview(panel)
        window.contentView = container
        glassOpacity = store.$data.map(\.opacity).removeDuplicates().sink { opacity in
            glass.alphaValue = min(1, max(0, opacity * 2))
        }
        window.isRestorable=false
        window.canHide=false
        var placement=NSRect(x:frame.maxX-w-16,y:frame.maxY-h-18,width:w,height:h)
        if let saved=UserDefaults.standard.string(forKey:"PanelFrame") {
            let rect=NSRectFromString(saved)
            if NSScreen.screens.contains(where:{$0.visibleFrame.intersection(rect).width >= 120 && $0.visibleFrame.intersection(rect).height >= 100}) {
                placement=rect
            }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window.setFrame(placement,display:true)
            self.window.orderFrontRegardless()
            self.window.delegate=self
        }
        let notifications = NSWorkspace.shared.notificationCenter
        notifications.addObserver(self,selector:#selector(sleeping),name:NSWorkspace.willSleepNotification,object:nil)
        notifications.addObserver(self,selector:#selector(waking),name:NSWorkspace.didWakeNotification,object:nil)
        rootPower=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("IOPMrootDomain"))
        mach_timebase_info(&timebase)
        let timer=Timer(timeInterval:1,repeats:true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer,forMode:.common)
        heartbeat=timer
        let menu = NSMenu()
        let edit = NSMenu(title:"编辑")
        for (name,action,key) in [("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] {
            edit.addItem(withTitle:name,action:NSSelectorFromString(action),keyEquivalent:key)
        }
        let item=NSMenuItem();item.submenu=edit;menu.addItem(item);NSApp.mainMenu=menu
    }
    func windowDidMove(_ notification: Notification) { savePosition() }
    func windowDidEndLiveResize(_ notification: Notification) { savePosition() }
    func savePosition() {
        UserDefaults.standard.set(NSStringFromRect(window.frame),forKey:"PanelFrame")
    }
    func tick() {
        let instant=Date(),uptime=mach_absolute_time()
        let awake=Double(uptime-lastUptime)*Double(timebase.numer)/Double(timebase.denom)/1_000_000_000
        if instant.timeIntervalSince(previousBeat)-awake > 3 {
            store.pause(at:previousBeat)
        }
        if rootPower != 0, let value=IORegistryEntryCreateCFProperty(rootPower,"AppleClamshellState" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? Bool {
            if value && !lidWasClosed { store.pause(at:instant) }
            lidWasClosed=value
        }
        store.checkpoint(at:instant)
        previousBeat=instant;lastUptime=uptime
    }
    @objc func sleeping() { store.pause(at:Date()) }
    @objc func waking() {
        // If the sleep notice was missed, stop at the last observed awake instant.
        store.pause(at:previousBeat)
        previousBeat=Date();lastUptime=mach_absolute_time()
    }
    func applicationWillTerminate(_ notification: Notification) {
        heartbeat?.invalidate()
        store?.pause(at:Date())
        if rootPower != 0 { IOObjectRelease(rootPower) }
        if lockFD >= 0 { close(lockFD) }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        window?.orderFrontRegardless();return true
    }
}

@main enum StudyApp {
    static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate=Application();app.delegate=delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
