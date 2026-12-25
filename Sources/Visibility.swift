import AppKit

/// A stale workspace snapshot can refer to a process which just resigned.
struct FrontGate {
    private var resigned = Set<pid_t>()
    mutating func leave(_ pid: pid_t) { resigned.insert(pid) }
    mutating func enter(_ pid: pid_t) { resigned.remove(pid) }
    func permits(_ pid: pid_t?, matches: Bool) -> Bool {
        guard let pid else { return false }
        return matches && !resigned.contains(pid)
    }
}

struct FrontWindow: Equatable {
    let pid: pid_t
    let number: CGWindowID
}

/// The only route back to visible is an uninterrupted run of matching samples.
/// No delayed callback can resurrect a window from a previous switch.
struct StableFront {
    static let delay = 0.65
    private var candidate: FrontWindow?
    private var since: TimeInterval = 0

    mutating func interrupt() { candidate = nil }

    mutating func ready(_ front: FrontWindow?, at now: TimeInterval) -> Bool {
        guard let front else { interrupt(); return false }
        if candidate != front {
            candidate = front
            since = now
            return false
        }
        return now - since >= Self.delay
    }
}

final class Visibility {
    private var gate = FrontGate()
    private var stable = StableFront()
    private var timer: Timer?

    func start(_ player: Player) {
        // NSWorkspace does not signal switches between windows of one process.
        // Check only window identity, and only while a followed app is active.
        let t = Timer(timeInterval:0.08, repeats:true) { [weak self, weak player] _ in
            if let player { self?.sample(player) }
        }
        timer = t
        RunLoop.main.add(t, forMode:.common)
        refresh(player)
    }

    deinit { timer?.invalidate() }

    func leave(_ app: NSRunningApplication, player: Player) {
        interrupt(player)
        if player.host?.includes(app.bundleIdentifier) == true || app.processIdentifier == getpid() {
            gate.leave(app.processIdentifier)
        }
    }

    func enter(_ app: NSRunningApplication, player: Player) {
        interrupt(player)
        gate.enter(app.processIdentifier)
    }

    /// Do this synchronously, before querying the destination or project.
    func interrupt(_ player: Player) {
        stable.interrupt()
        guard let panel = player.window, !panel.isMiniaturized, panel.attachedSheet == nil else { return }
        panel.conceal()
    }

    func refresh(_ player: Player) {
        interrupt(player)
        player.window?.applyPin(player.pinned, following:player.host != nil)
        sample(player)
    }

    private func sample(_ player: Player) {
        guard let panel = player.window, !panel.isMiniaturized, panel.attachedSheet == nil else { return }
        let front = currentWindow(player.host)
        if stable.ready(front, at:ProcessInfo.processInfo.systemUptime) {
            panel.reveal()
        } else {
            panel.conceal()
        }
    }

    private func currentWindow(_ host: HostApp?) -> FrontWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.isActive else { return nil }
        let pid = app.processIdentifier
        // Dock reopen and Keyflow's own Activity window must remain usable.
        if pid == getpid() {
            return NSApp.isActive ? FrontWindow(pid:pid, number:0) : nil
        }
        guard let host else { return FrontWindow(pid:pid, number:0) }
        guard gate.permits(pid, matches:host.includes(app.bundleIdentifier)) else { return nil }
        // Require WindowServer and NSWorkspace to agree. Ignore the floating
        // panel, menus and system overlays. No window titles or pixels needed.
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String:Any]] else { return nil }
        for row in rows {
            guard row[kCGWindowLayer as String] as? Int == 0,
                  let owner = row[kCGWindowOwnerPID as String] as? pid_t,
                  let number = row[kCGWindowNumber as String] as? CGWindowID,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let rect = row[kCGWindowBounds as String] as? [String:Any],
                  (rect["Width"] as? Double ?? 0) >= 100,
                  (rect["Height"] as? Double ?? 0) >= 60 else { continue }
            return owner == pid ? FrontWindow(pid:pid, number:number) : nil
        }
        return nil
    }
}
