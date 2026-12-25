import AppKit
import Foundation

struct Edit: Identifiable {
    let id = UUID()
    let project: String
    let time = Date()
    let patch: Patch
    var unread = false
    var cost: Int { patch.before.utf8.count + patch.after.utf8.count + patch.rows.count * 130 }
}

final class Activity: ObservableObject {
    @Published private(set) var edits: [Edit] = []
    private var bytes = 0
    func record(_ patch: Patch, in project:String, unread:Bool = false) {
        let entry = Edit(project:project, patch:patch, unread:unread)
        bytes += entry.cost
        edits.insert(entry, at:0)
        while edits.count > 160 || bytes > 24 * 1024 * 1024 {
            bytes -= edits.removeLast().cost
        }
    }
    var unreadCounts: [String:Int] {
        edits.reduce(into:[:]) { counts, edit in
            if edit.unread { counts[edit.project,default:0] += 1 }
        }
    }
    func pending(_ project:String) -> [UUID] {
        edits.reversed().compactMap { $0.project == project && $0.unread ? $0.id : nil }
    }
    func consume(_ id:UUID) -> Patch? {
        guard let i = edits.firstIndex(where:{ $0.id == id }) else { return nil }
        edits[i].unread = false
        return edits[i].patch
    }
    func markRead(_ project:String, file:String, version:UUID?) {
        for i in edits.indices where edits[i].unread && edits[i].project == project &&
            edits[i].patch.path == file && (version == nil || version == edits[i].id) {
            edits[i].unread = false
        }
    }
    func files(in project:String) -> [Edit] {
        var seen = Set<String>()
        return edits.filter { $0.project == project && seen.insert($0.patch.path).inserted }
    }
    func versions(in project:String, path:String) -> [Edit] {
        edits.filter { $0.project == project && $0.patch.path == path }
    }
    func clear(_ project:String) {
        edits.removeAll { $0.project == project }
        bytes = edits.reduce(0) { $0 + $1.cost }
    }
}

/// Only starts a command explicitly entered and submitted in the Activity window.
final class Console: ObservableObject {
    @Published var command = ""
    @Published private(set) var output = ""
    @Published private(set) var running = false
    @Published private(set) var result = "Ready"
    @Published private(set) var directory = ""
    private var process: Process?
    private var generation = 0

    func start(in folder: URL) {
        let input = command.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !running, !input.isEmpty else { return }
        generation += 1
        let token = generation
        let task = Process()
        process = task
        task.executableURL = URL(fileURLWithPath:"/bin/zsh")
        task.arguments = ["-f","-c",input]
        task.currentDirectoryURL = folder
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = [folder.appendingPathComponent(".venv/bin").path,
                       NSHomeDirectory()+"/.local/bin", "/opt/homebrew/bin","/usr/local/bin",
                       env["PATH"] ?? "/usr/bin:/bin"].joined(separator:":")
        env["PYTHONUNBUFFERED"] = "1"
        env["NO_COLOR"] = "1"
        env["TERM"] = "dumb"
        task.environment = env
        task.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        directory = folder.path
        output = "$ " + input + "\n"
        let start = Date()
        do { try task.run() } catch {
            result = "Could not run"
            output += error.localizedDescription
            process = nil
            return
        }
        running = true
        result = "Running"
        try? pipe.fileHandleForWriting.close()
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let handle = pipe.fileHandleForReading
            var pending = Data()
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                pending.append(chunk)
                // Preserve incomplete UTF-8 sequences split across pipe reads.
                var count = pending.count
                if let tail = pending.suffix(4).lastIndex(where:{ $0 & 0xC0 != 0x80 }) {
                    let b = pending[tail]
                    let expected = b >= 240 ? 4 : b >= 224 ? 3 : b >= 192 ? 2 : 1
                    if pending.endIndex-tail < expected { count = tail - pending.startIndex }
                }
                let text = String(decoding:pending.prefix(count),as:UTF8.self)
                pending.removeFirst(count)
                DispatchQueue.main.sync {
                    if let self, self.generation == token {
                        self.output += text
                        if self.output.utf8.count > 256_000 {
                            self.output = "[Earlier output trimmed]\n" + String(self.output.suffix(100_000))
                        }
                    }
                }
            }
            task.waitUntilExit()
            let rest = String(decoding:pending, as:UTF8.self)
            let code = task.terminationStatus
            let duration = String(format:"%.2f",Date().timeIntervalSince(start))
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token else { return }
                self.output += rest
                self.result = "Exit \(code) · \(duration)s"
                self.running = false
                self.process = nil
            }
        }
    }
    func stop() {
        if let process, process.isRunning { process.terminate() }
    }
}
