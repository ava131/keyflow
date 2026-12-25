import AppKit
import Darwin

/// Observe executable names only within a supported desktop client's process
/// tree and the watched project. Never inspect process arguments or environment.
enum ActiveTools {
    static func names(_ roots:[pid_t:String], project:String, since:Date) -> [String] {
        var queue = Array(roots.map { ($0.key,$0.value) })
        var seen = Set<pid_t>()
        var names = Set<String>()
        let allowed = ["python","node","deno","bun","go","rustc","cargo","swift","pytest","make","cmake","npm","java","gradle","ruby","pnpm","yarn","git","clang","gcc","uv"]
        var children = [pid_t](repeating:0,count:128)
        var index = 0
        while index < queue.count && index < 240 {
            let (pid, source) = queue[index]
            index += 1
            guard seen.insert(pid).inserted else { continue }
            let count = proc_listchildpids(pid, &children, Int32(children.count * MemoryLayout<pid_t>.size))
            if count <= 0 { continue }
            for child in children.prefix(min(Int(count),children.count)) where child > 0 {
                queue.append((child,source))
                var buffer = [CChar](repeating:0,count:128)
                guard proc_name(child,&buffer,UInt32(buffer.count)) > 0 else { continue }
                let name = String(cString:buffer)
                let executable = name.lowercased()
                guard allowed.contains(where:{ executable == $0 || (executable.hasPrefix($0) &&
                    executable.dropFirst($0.count).first?.isNumber == true) }) else { continue }
                // Ignore pre-existing terminals, runtime helpers and language servers.
                var bsd = proc_bsdinfo()
                let length = Int32(MemoryLayout<proc_bsdinfo>.size)
                guard proc_pidinfo(child, PROC_PIDTBSDINFO, 0, &bsd, length) == length,
                      Double(bsd.pbi_start_tvsec) + Double(bsd.pbi_start_tvusec) / 1e6 >= since.timeIntervalSince1970
                    else { continue }
                var info = proc_vnodepathinfo()
                let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
                guard proc_pidinfo(child,PROC_PIDVNODEPATHINFO,0,&info,size) == size else { continue }
                let path = withUnsafeBytes(of:&info.pvi_cdir.vip_path) { ptr in
                    String(decoding:ptr.prefix(while:{$0 != 0}),as:UTF8.self)
                }
                guard path == project || path.hasPrefix(project + "/") else { continue }
                names.insert(source + " · " + name)
            }
        }
        return names.sorted()
    }
}

private final class LogPoller {
    let resolver: ProjectResolver
    init(_ resolver: ProjectResolver) { self.resolver = resolver }
    var logs: [URL:AgentLog] = [:]
    var nextLookup = Date.distantPast

    func poll(project:String, since:Date) -> [AgentCommand] {
        if Date() >= nextLookup {
            let files = resolver.commandFiles(project:project)
            for (file,host) in files where logs[file] == nil {
                logs[file] = AgentLog(file,host:host,project:project,since:since)
            }
            if logs.count > 64 { logs = logs.filter { files[$0.key] != nil } }
            nextLookup = Date().addingTimeInterval(2)
        }
        return logs.values.flatMap { $0.poll() }.sorted { $0.date < $1.date }
    }
}

final class AgentFeed: ObservableObject {
    @Published private(set) var events: [AgentCommand] = []
    @Published private(set) var active: [String] = []
    @Published private(set) var preview: AgentCommand?
    @Published private(set) var enabled = !UserDefaults.standard.bool(forKey:"agentCommandsOff")
    @Published var showAI = false
    private var projects = Set<String>()
    private var since = [String:Date]()
    private let queue = DispatchQueue(label:"keyflow.agent-events",qos:.utility)
    // Only touched on the worker queue. Switching the foreground leaves every
    // existing file offset and outstanding tool call intact.
    private let resolver = ProjectResolver()
    private var readers = [String:(Date,LogPoller)]()
    private var busy = false
    private var timer: Timer?
    private var folder = ""
    private var history: [(String, AgentCommand)] = []
    private var previewUntil = Date.distantPast

    func watch(_ url:URL, projects paths:Set<String>) {
        let changed = folder != url.path
        folder = url.path
        projects = paths
        let wanted = enabled ? projects : []
        for i in history.indices where !wanted.contains(history[i].0) && history[i].1.running {
            history[i].1.status = "Tracking stopped"
        }
        since = since.filter { wanted.contains($0.key) }
        for path in wanted where since[path] == nil { since[path] = Date() }
        if changed || !enabled {
            preview = nil
            active = []
        }
        events = history.filter { $0.0 == folder }.map { $0.1 }
        guard enabled else {
            timer?.invalidate()
            timer = nil
            queue.async { [self] in readers.removeAll() }
            return
        }
        if timer == nil {
            let t = Timer(timeInterval:0.5,repeats:true) { [weak self] _ in self?.tick() }
            t.tolerance = 0.08
            timer = t
            RunLoop.main.add(t, forMode:.common)
        }
        tick()
    }

    func setEnabled(_ on:Bool) {
        UserDefaults.standard.set(!on,forKey:"agentCommandsOff")
        enabled = on
        if !on { history.removeAll() }
        if !folder.isEmpty { watch(URL(fileURLWithPath:folder), projects:projects) }
    }

    func clear() {
        history.removeAll { $0.0 == folder }
        events = []
        preview = nil
    }

    private func tick() {
        guard enabled, !busy, !folder.isEmpty else { return }
        if preview != nil && previewUntil < Date() { preview = nil }
        let root = folder, dates = since
        guard let date = dates[root] else { return }
        let roots = NSWorkspace.shared.runningApplications.reduce(into:[pid_t:String]()) { map, app in
            if let host = HostApp.clients.first(where:{ $0.id == app.bundleIdentifier }) {
                map[app.processIdentifier] = host.title
            }
        }
        busy = true
        queue.async { [self] in
            let live = ActiveTools.names(roots,project:root,since:date)
            readers = readers.filter { dates[$0.key] == $0.value.0 }
            var incoming = [(String,AgentCommand)]()
            for (path, start) in dates {
                let reader = readers[path]?.1 ?? LogPoller(resolver)
                readers[path] = (start,reader)
                incoming += reader.poll(project:path,since:start).map { (path,$0) }
            }
            let changes = incoming.sorted { $0.1.date < $1.1.date }
            DispatchQueue.main.async { [self] in
                busy = false
                guard enabled else { return }
                if folder == root && since[root] == date && live != active {
                    if !live.isEmpty && preview?.running == false { preview = nil }
                    active = live
                }
                for (path,item) in changes where since[path] == dates[path] {
                    history.removeAll { $0.0 == path && $0.1.id == item.id }
                    history.insert((path,item),at:0)
                    if path == folder {
                        preview = item
                        previewUntil = Date().addingTimeInterval(item.running ? 12 : 4)
                    }
                }
                if !changes.isEmpty {
                    history = Array(history.prefix(60))
                    events = history.filter { $0.0 == folder }.map { $0.1 }
                }
            }
        }
    }
}
