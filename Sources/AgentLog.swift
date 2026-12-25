import Foundation

struct AgentCommand: Identifiable, Equatable {
    let id: String
    let source: String
    let command: String
    var output = ""
    var status = "Running"
    var date = Date()
    var running: Bool { status == "Running" || status == "Background" }
}

enum CommandText {
    static func clean(_ input:String, limit:Int = 65536) -> String {
        var text = String(input.suffix(limit))
        text = text.replacingOccurrences(of:"\r\n",with:"\n")
        text = text.replacingOccurrences(of:"\u{1b}\\[[0-9;?]*[A-Za-z]",with:"",options:.regularExpression)
        for pattern in [
            #"(?i)\b(bearer\s+)[^\s"']+"#,
            #"(?i)\b([a-z0-9_]*(?:password|api_key|token|secret)\s*[=:]\s*["']?)[^\s"']+"#,
            #"(?i)(--(?:api-key|password|token)\s+)[^\s]+"#,
            #"()(?:sk-[a-zA-Z0-9_-]{20,}|gh[pousr]_[a-zA-Z0-9_]{24,})"#
        ] { text = text.replacingOccurrences(of:pattern,with:"$1••••",options:.regularExpression) }
        return input.utf8.count > limit && input.count > limit ? "[Earlier text trimmed]\n" + text : text
    }
}

/// Each file has a separate call namespace. Ignore chat messages and all tools
/// except known shell calls; tool output is only paired with a matching call.
final class AgentLog {
    typealias Object = [String:Any]
    let host: HostApp
    let file: URL
    let project: String
    let since: Date
    private var offset: UInt64?
    private var inode: UInt64?
    private var pending: [String:AgentCommand] = [:]
    private var partial = Data()
    private var skipLine = false
    private var lastSize: UInt64 = 0
    private let iso = ISO8601DateFormatter()
    private let precise = ISO8601DateFormatter()

    init(_ file:URL, host:HostApp, project:String, since:Date) {
        self.host = host; self.file = file; self.project = project; self.since = since
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    private func valid(_ raw:String?) -> Bool {
        guard let raw, !raw.isEmpty else { return true }
        let url: URL
        if raw.hasPrefix("/") { url = URL(fileURLWithPath:raw) }
        else if let file = URL(string:raw), file.isFileURL,
                file.host == nil || file.host == "" || file.host == "localhost" { url = file }
        else { return false }
        let path = url.standardizedFileURL.path
        return path == project || path.hasPrefix(project + "/")
    }

    private func entry(_ id:String, _ text:String, date:Date) -> AgentCommand {
        AgentCommand(id:file.path + ":" + id, source:host.title,
                     command:CommandText.clean(text,limit:8192), date:date)
    }

    private func begin(_ id:String, _ command:String, _ date:Date) -> AgentCommand {
        if pending.count >= 128 { pending.removeValue(forKey:pending.keys.first!) }
        let item = entry(id,command,date:date)
        pending[id] = item
        return item
    }

    func parse(_ line:Data) -> [AgentCommand] {
        guard let object = try? JSONSerialization.jsonObject(with:line) as? Object else { return [] }
        if host == .deepSeek {
            guard let id = object["id"] as? String, let ms = object["time"] as? Double else { return [] }
            let date = Date(timeIntervalSince1970:ms/1000)
            guard date >= since else { return [] }
            if let cmd = object["command"] as? String, valid(object["cwd"] as? String) {
                return [begin(id,cmd,date)]
            }
            guard var item = pending.removeValue(forKey:id), let text = object["output"] as? String else { return [] }
            item.output = CommandText.clean(text)
            item.status = (object["exit"] as? Int).map { "Exit \($0)" } ?? (object["failed"] as? Bool == true ? "Failed" : "Done")
            item.date = date
            return [item]
        }
        let stamp = (object["timestamp"] ?? object["created_at"]) as? String ?? ""
        guard let date = precise.date(from:stamp) ?? iso.date(from:stamp), date >= since else { return [] }
        if host == .codex {
            guard object["type"] as? String == "event_msg", let p = object["payload"] as? Object,
                  let type = p["type"] as? String else { return [] }
            let item = p["item"] as? Object ?? p
            guard (["item_started","item_completed"].contains(type) && item["type"] as? String == "CommandExecution")
                    || ["exec_command_begin","exec_command_end"].contains(type),
                  valid(item["cwd"] as? String),
                  let id = (item["id"] ?? item["call_id"]) as? String else { return [] }
            let parts = item["command"] as? [String] ?? []
            let command = parts.count == 3 && ["-lc","-c"].contains(parts[1]) ? parts[2] :
                (item["command"] as? String ?? parts.joined(separator:" "))
            guard !command.isEmpty else { return [] }
            var result = entry(id,command,date:date)
            if type == "item_completed" || type == "exec_command_end" {
                let body = item["aggregated_output"] as? String ??
                    ((item["stdout"] as? String ?? "") + (item["stderr"] as? String ?? ""))
                result.output = CommandText.clean(body)
                result.status = (item["exit_code"] as? Int).map { "Exit \($0)" } ??
                    (item["status"] as? String == "failed" ? "Failed" : "Done")
            }
            return [result]
        }
        guard let step = object["step_index"] as? Int else { return [] }
        if let tools = object["tool_calls"] as? [Object] {
            return tools.enumerated().compactMap { i, tool in
                guard tool["name"] as? String == "run_command", let args = tool["args"] as? Object,
                      valid(args["Cwd"] as? String), let cmd = args["CommandLine"] as? String else { return nil }
                return begin(String(step+i+1),cmd,date)
            }
        }
        guard let content = object["content"] as? String, let type = object["type"] as? String else { return [] }
        var key = String(step)
        if type == "SYSTEM_MESSAGE" {
            guard let range = content.range(of:#"/task-\d+\b"#,options:.regularExpression),
                  content.contains("Command exited") || content.contains("Command output:") else { return [] }
            key = String(content[range].dropFirst(6))
        } else if type != "GENERIC" { return [] }
        guard var item = pending.removeValue(forKey:key) else { return [] }
        item.date = date
        if content.contains("Tool is running as a background task") {
            item.status = "Background"; pending[key] = item
        } else {
            let exit = object["exit_code"] as? Int ?? content.range(of:#"Command exited with code -?\d+"#,options:.regularExpression)
                .flatMap { Int(content[$0].split(separator:" ").last ?? "") }
            item.status = exit.map { "Exit \($0)" } ?? (object["error"] == nil ? "Done" : "Failed")
            let text = content.range(of:"Command output:\n").map { String(content[$0.upperBound...]) } ?? content
            item.output = CommandText.clean(text)
        }
        return [item]
    }

    func poll() -> [AgentCommand] {
        guard let attr = try? FileManager.default.attributesOfItem(atPath:file.path),
              attr[.type] as? FileAttributeType == .typeRegular,
              let size = (attr[.size] as? NSNumber)?.uint64Value,
              let index = (attr[.systemFileNumber] as? NSNumber)?.uint64Value else { return [] }
        if inode != index || size < lastSize {
            inode = index; pending.removeAll(); partial.removeAll(); skipLine = false
            let old = (attr[.modificationDate] as? Date ?? .distantPast) < since
            offset = old ? size : (size > 2_097_152 ? size - 2_097_152 : 0)
            skipLine = !old && offset != 0
            lastSize = 0
        }
        guard let start = offset, size > start else { return [] }
        if host == .deepSeek {
            guard size != lastSize || size - start > 16_777_216 else { return [] }
            lastSize = size
            return compressed(start)
        }
        lastSize = size
        guard let stream = try? FileHandle(forReadingFrom:file) else { return [] }
        defer { try? stream.close() }
        do {
            try stream.seek(toOffset:start)
            guard let block = try stream.read(upToCount:2_097_152) else { return [] }
            offset = start + UInt64(block.count)
            partial.append(block)
        } catch { return [] }
        var output = [AgentCommand]()
        while let end = partial.firstIndex(of:10) {
            let line = partial[..<end]
            if !skipLine && line.count < 4_194_304 &&
                (host != .codex || line.range(of:Data("CommandExecution".utf8)) != nil ||
                 line.range(of:Data("exec_command_".utf8)) != nil) {
                output.append(contentsOf:parse(line))
            }
            skipLine = false
            partial.removeSubrange(...end)
        }
        if partial.count > 4_194_304 { partial.removeAll(); skipLine = true }
        return output
    }

    static let node = ["/usr/local/bin/node","/opt/homebrew/bin/node"].first { FileManager.default.isExecutableFile(atPath:$0) }
    private func compressed(_ start:UInt64) -> [AgentCommand] {
        guard let node = Self.node, let reader = Bundle.main.url(forResource:"dsh-events",withExtension:"cjs") ??
            Bundle.main.executableURL?.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/dsh-events.cjs")
            else { return [] }
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath:node)
        task.environment = ["PATH":"/usr/bin:/bin"]
        task.arguments = [reader.path,file.path,String(start)] + pending.keys.filter {
            $0.utf8.count <= 256 && !$0.contains("\0")
        }
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return [] }
        try? pipe.fileHandleForWriting.close()
        let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return [] }
        var results = [AgentCommand]()
        for line in bytes.split(separator:10) {
            if line.starts(with:Data("{\"offset\":".utf8)),
               let footer = try? JSONSerialization.jsonObject(with:line) as? Object,
               let n = footer["offset"] as? NSNumber { offset = n.uint64Value }
            else { results.append(contentsOf:parse(line)) }
        }
        return results
    }
}
