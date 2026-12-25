import SwiftUI
import AppKit

@main
final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let player = Player()
    private var window:PlaybackPanel!
    private var review: NSWindow?
    private var observation: NSKeyValueObservation?
    private var openedFolder = false
    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        window = PlaybackPanel()
        let menu = NSMenu()
        let file = NSMenu()
        let item = NSMenuItem()
        menu.addItem(item)
        item.submenu = file
        file.addItem(withTitle:"Open folder…",action:#selector(chooseFolder),keyEquivalent:"o").target = self
        file.addItem(withTitle:"Activity…",action:#selector(showActivity),keyEquivalent:"l").target = self
        file.addItem(withTitle:"Close window",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        file.addItem(withTitle:"Quit Keyflow",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit = NSMenu(title:"Edit")
        let editItem = NSMenuItem()
        menu.addItem(editItem)
        editItem.submenu = edit
        for (title,action,key) in [("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle:title, action:NSSelectorFromString(action), keyEquivalent:key)
        }
        NSApp.mainMenu = menu
        window.delegate = self
        player.window = window
        player.openActivity = { [weak self] in self?.showActivity() }
        let view = NSHostingView(rootView: Panel(player:player))
        view.sizingOptions = []
        window.contentView = view
        window.center()
        window.setFrameAutosaveName("KeyflowWindow")
        let prefs = UserDefaults.standard
        if let id = prefs.string(forKey: "hostID"), let title = prefs.string(forKey: "hostTitle") {
            player.host = HostApp(id: id, title: title)
        }
        let rate = prefs.double(forKey:"rate")
        if [0.5,1,2,4].contains(rate) { player.speed = rate }
        player.automatic = !prefs.bool(forKey:"manualProject")
        if !openedFolder, let path = prefs.string(forKey:"lastProject"),
           FileManager.default.fileExists(atPath:path) {
            player.watch(URL(fileURLWithPath:path))
        }
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector:#selector(deactivated(_:)),
                       name:NSWorkspace.didDeactivateApplicationNotification, object:nil)
        nc.addObserver(self, selector:#selector(entered(_:)),
                       name:NSWorkspace.didActivateApplicationNotification, object:nil)
        nc.addObserver(self, selector:#selector(activated),
                       name:NSWorkspace.activeSpaceDidChangeNotification, object:nil)
        observation = NSWorkspace.shared.observe(\.frontmostApplication, options: [.prior, .new]) { [weak self] _, _ in
            if Thread.isMainThread { self?.activated() }
            else { DispatchQueue.main.async { self?.activated() } }
        }
        player.follower.start(player)
        player.visibility.start(player)
    }

    @objc private func deactivated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        player.visibility.leave(app, player:player)
    }

    @objc private func entered(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        player.visibility.enter(app, player:player)
        player.follower.check()
    }

    @objc private func activated() {
        player.visibility.interrupt(player)
        player.follower.check()
    }

    @objc private func showActivity() {
        if review == nil {
            let panel = NSWindow(contentRect:NSRect(x:0,y:0,width:864,height:550),
                    styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
            panel.title = "Keyflow · Activity"
            panel.minSize = NSSize(width:640,height:360)
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .canJoinAllApplications]
            panel.contentView = NSHostingView(rootView:ActivityView(player:player, activity:player.activity, feed:player.agents))
            panel.center()
            panel.setFrameAutosaveName("KeyflowActivity")
            review = panel
        }
        NSApp.activate(ignoringOtherApps:true)
        review?.makeKeyAndOrderFront(nil)
    }

    // macOS delivers folders opened with "open -g -a Keyflow.app <dir>" here.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first, url.isFileURL,
              (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return }
        openedFolder = true
        let project = url.standardizedFileURL
        if player.folder?.standardizedFileURL.path != project.path || player.status.warning {
            player.watch(project)
        }
        DispatchQueue.main.async { [weak self] in self?.player.updateVisibility() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if window.isMiniaturized { window.deminiaturize(nil) }
        player.visibility.interrupt(player)
        return false
    }
    @objc private func chooseFolder() { player.choose() }
    func windowWillClose(_ notification:Notification) { player.console.stop(); NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification:Notification) { player.console.stop() }
}
