import AppKit

// Run explicitly on a Mac with a graphical session. A separate host app enters
// native full screen while our production panel remains in its own process.
@main
final class FullScreenCheck: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var companion: Process?
    var entered = false
    let signalPipe = Pipe()

    static func main() {
        let app = NSApplication.shared
        let delegate = FullScreenCheck()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--companion") {
            let panel = PlaybackPanel()
            window = panel
            panel.applyPin(false)
            precondition(panel.level == .normal && !panel.collectionBehavior.contains(.canJoinAllSpaces))
            panel.applyPin(true)
            precondition(panel.level == .floating && !panel.hidesOnDeactivate)
            precondition(panel.collectionBehavior.contains(.canJoinAllSpaces))
            panel.applyPin(true, following:true)
            precondition(!panel.collectionBehavior.contains(.canJoinAllSpaces))
            precondition(panel.collectionBehavior.contains(.moveToActiveSpace))
            panel.contentView = label("Keyflow · Full screen test")
            panel.center()
            panel.reveal()
            panel.conceal()
            precondition(!panel.isVisible && panel.alphaValue == 0)
            print("PASS: immediate hide before entering another Space")
            DispatchQueue.global().async {
                guard let signal = try? FileHandle.standardInput.read(upToCount:1),
                      signal == Data([1]) else { exit(1) }
                DispatchQueue.main.asyncAfter(deadline:.now()+0.65) {
                    precondition(!panel.isVisible && panel.alphaValue == 0)
                    panel.reveal()
                }
                DispatchQueue.main.asyncAfter(deadline:.now()+0.92) {
                    let isVisible = panel.occlusionState.contains(.visible)
                    print("panel on space",panel.isOnActiveSpace,"visible",isVisible,
                          "active",NSApp.isActive)
                    if panel.isOnActiveSpace && isVisible && !NSApp.isActive {
                        print("PASS: visible on active full-screen Space with another app focused")
                        exit(0)
                    }
                    exit(1)
                }
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+6) { exit(1) }
            return
        }
        window = NSWindow(contentRect: NSRect(x:0,y:0,width:650,height:490),
                          styleMask:[.titled,.resizable,.closable], backing:.buffered, defer:false)
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentView = label("全屏测试中，完成后自动关闭")
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        let process = Process()
        companion = process
        process.executableURL = Bundle.main.executableURL
        process.standardInput = signalPipe
        process.arguments = ["--companion"]
        try! process.run()
        DispatchQueue.main.asyncAfter(deadline: .now()+0.65) { [self] in
            window.toggleFullScreen(nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now()+8) { exit(1) }
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        entered = true
        let full = window.styleMask.contains(.fullScreen)
        print("host full screen",full,"active",NSApp.isActive)
        signalPipe.fileHandleForWriting.write(Data([full && NSApp.isActive ? 1 : 0]))
        DispatchQueue.main.asyncAfter(deadline: .now()+1.25) { [self] in
            window.toggleFullScreen(nil)
        }
    }
    func windowDidExitFullScreen(_ notification: Notification) {
        guard entered, let companion else { exit(1) }
        companion.waitUntilExit()
        exit(companion.terminationStatus)
    }
    private func label(_ text: String) -> NSView {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: 20)
        field.alignment = .center
        return field
    }
}
