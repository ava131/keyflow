import SwiftUI
import AppKit

final class Player: NSObject, ObservableObject {
    @Published var host: HostApp?
    @Published private(set) var showingDemo = false
    private var previous: (patch: Patch?, step: Int, paused: Bool)?

    let visibility = Visibility()
    let agents = AgentFeed()
    let activity = Activity()
    let console = Console()
    let follower = ProjectFollower()
    var openActivity: (() -> Void)?
    @Published var automatic = true
    func setAutomatic(_ enabled: Bool) {
        automatic = enabled
        UserDefaults.standard.set(!enabled, forKey:"manualProject")
        follower.reset()
        if !enabled, let folder { synchronize([folder]) }
    }
    func select(_ project: URL) {
        setAutomatic(false)
        if folder?.path != project.path || status.warning { watch(project) }
    }
    func replay(_ item: Patch) {
        if showingDemo { endDemo() }
        play(item)
    }
    private var watchers: [String:Watcher] = [:]
    @Published private(set) var monitored: [String:WatchStatus] = [:]
    @Published private(set) var reviewing: String?
    private var projectOrder: [String] = []
    private var backlog: [UUID] = []
    private var savedLive: (patch:Patch?, step:Int, paused:Bool, backlog:[UUID])?
    var displayProject: String? { reviewing ?? folder?.path }
    var waitingCount: Int { backlog.count + (reviewing == nil ? queue.count : 0) }

    deinit { for watcher in watchers.values { watcher.stop() } }
    weak var window:PlaybackPanel?
    @Published var folder: URL?
    @Published var status: WatchStatus = .idle
    @Published var pinned = true { didSet { window?.applyPin(pinned, following:host != nil) } }
    @Published var speed = 1.0
    @Published var paused = false
    @Published var patch: Patch?
    @Published var revision = 0
    @Published var step = 0
    @Published var queue: [Patch] = []
    private var timer:Timer?
    private var last = 0.0
    private var fraction = 0.0
    var playing: Bool { step < (patch?.steps ?? 0) }
    var progress:Double { Double(step) / Double(max(1,patch?.steps ?? 0)) }
    func choose() {
        let panel = NSOpenPanel()
        panel.title = "Choose a project folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "Watch folder"
        guard let window else { return }
        panel.beginSheetModal(for:window) { [weak self] response in
            if response == .OK, let url = panel.url { self?.select(url) }
        }
    }
    func watch(_ url:URL) {
        follow(url,background:[],retry:true)
    }

    func follow(_ target:URL, background:[URL], retry:Bool = false) {
        let root = target
        let changed = folder?.path != root.path
        if changed {
            timer?.invalidate()
            revision += 1
            previous = nil
            showingDemo = false
            savedLive = nil
            reviewing = nil
            queue.removeAll()
            paused = false
            step = 0
            patch = nil
            folder = root
            status = monitored[root.path] ?? .scanning
            if window != nil { UserDefaults.standard.set(root.path, forKey:"lastProject") }
        }
        if retry && status.warning { remove(root.path) }
        var paths = [root.path]
        if automatic {
            for path in background.map({ $0.standardizedFileURL.path }) + projectOrder
                where !paths.contains(path) && paths.count < 6 {
                paths.append(path)
            }
        }
        if changed || projectOrder != paths || watchers[root.path] == nil {
            synchronize(paths.map { URL(fileURLWithPath:$0) })
        }
        if changed {
            backlog = activity.pending(root.path)
            _ = advance()
        }
    }

    private func remove(_ path:String) {
        watchers.removeValue(forKey:path)?.stop()
        monitored[path] = nil
    }

    private func synchronize(_ urls:[URL]) {
        projectOrder = urls.map { $0.path }
        for path in Array(watchers.keys) where !projectOrder.contains(path) { remove(path) }
        for url in urls where watchers[url.path] == nil {
            let path = url.path
            let watcher = Watcher()
            watchers[path] = watcher
            monitored[path] = .scanning
            if path == folder?.path { status = .scanning }
            watcher.start(url,status:{ [weak self,weak watcher] state in
                DispatchQueue.main.async {
                    guard let self, let watcher, self.watchers[path] === watcher else { return }
                    self.monitored[path] = state
                    if self.folder?.path == path { self.status = state }
                }
            },output:{ [weak self,weak watcher] delta in
                DispatchQueue.main.async {
                    guard let self, let watcher, self.watchers[path] === watcher else { return }
                    self.receive(delta, project:path)
                }
            })
        }
        if window != nil, let folder {
            agents.watch(folder, projects:Set(projectOrder))
        }
    }

    private func receive(_ delta:Patch, project:String) {
        // For nested workspaces only the most specific observer owns this edit.
        let absolute = project + "/" + delta.path
        guard !projectOrder.contains(where:{ $0.count > project.count && absolute.hasPrefix($0 + "/") }) else { return }
        let live = project == folder?.path
        activity.record(delta,in:project,unread:!live)
        guard live else { return }
        if showingDemo { endDemo() }
        if reviewing == nil && !playing && !paused && waitingCount == 0 {
            play(delta)
        } else {
            if queue.count == 24 { queue.removeFirst() }
            queue.append(delta)
        }
    }

    // A review borrows the canvas without changing the followed folder or
    // redirecting incoming commands. Consume each unread edit only on display.
    func review(_ project:String, patch selected:Patch? = nil) {
        if showingDemo { endDemo() }
        if reviewing != nil { returnToLive() }
        let ids = selected == nil ? activity.pending(project) : []
        let latest = selected ?? activity.edits.first(where:{ $0.project == project })?.patch
        guard let latest else { return }
        if project != folder?.path {
            savedLive = (patch,step,paused,backlog)
            reviewing = project
        }
        backlog = ids
        if ids.isEmpty { play(latest) }
        else { _ = advance() }
    }

    func returnToLive() {
        guard let saved = savedLive else { return }
        timer?.invalidate()
        revision += 1
        savedLive = nil
        reviewing = nil
        patch = saved.patch
        step = saved.step
        paused = saved.paused
        backlog = saved.backlog
        if !paused {
            if playing { startTimer() }
            else { _ = advance() }
        }
    }

    @discardableResult private func advance() -> Bool {
        while !backlog.isEmpty {
            if let next = activity.consume(backlog.removeFirst()) {
                play(next)
                return true
            }
        }
        if reviewing != nil { returnToLive(); return true }
        if !queue.isEmpty { play(queue.removeFirst()); return true }
        return false
    }

    func demo() {
        if reviewing != nil { returnToLive() }
        if !showingDemo {
            previous = (patch, step, paused)
            showingDemo = true
        }
        play(.demo)
    }

    func endDemo() {
        guard let saved = previous else { return }
        timer?.invalidate()
        previous = nil
        showingDemo = false
        revision += 1
        patch = saved.patch
        step = saved.step
        paused = saved.paused
        if !paused {
            if playing { startTimer() }
            else { _ = advance() }
        }
    }

    func play(_ change:Patch) {
        patch = change
        revision += 1
        step = 0
        fraction = 0
        paused = false
        startTimer()
    }
    func toggle() {
        if showingDemo && !playing { endDemo(); return }
        paused.toggle()
        if paused { timer?.invalidate() }
        else if !playing { _ = advance() }
        else if playing { startTimer() }
    }
    func skip() {
        if showingDemo { endDemo(); return }
        step = patch?.steps ?? 0
        timer?.invalidate()
        _ = advance()
    }
    private func startTimer() {
        timer?.invalidate()
        last = ProcessInfo.processInfo.systemUptime
        let t = Timer(timeInterval:1.0/60,repeats:true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t,forMode:.common)
        timer = t
    }
    private func tick() {
        guard let patch, !paused else { timer?.invalidate(); return }
        let now = ProcessInfo.processInfo.systemUptime
        let rate = max(60.0, Double(patch.steps) / 7.0) * speed
        fraction += min(now-last,0.1)*rate
        last = now
        let amount = Int(fraction)
        fraction -= Double(amount)
        if amount > 0 { step = min(patch.steps,step+amount) }
        if !playing {
            timer?.invalidate()
            if showingDemo {
                let old = revision
                DispatchQueue.main.asyncAfter(deadline:.now()+0.15) { [weak self] in
                    guard let self, self.revision == old && !self.paused else { return }
                    self.endDemo()
                }
                return
            }
            guard waitingCount > 0 || reviewing != nil else { return }
            let old = revision
            let hold = reviewing != nil && backlog.isEmpty ? 1.5 : 0.30
            DispatchQueue.main.asyncAfter(deadline:.now()+hold) { [weak self] in
                guard let self, old == self.revision, !self.paused else { return }
                self.advance()
            }
        }
    }
}
