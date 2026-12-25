import Foundation

@main struct CommandTests {
    static func main() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:dir) }
        let file = dir.appendingPathComponent("session.jsonl")
        let root = "/work/test project"
        let time = ISO8601DateFormatter().string(from:Date())
        let start = Date().addingTimeInterval(-5)
        let codex = AgentLog(file,host:.codex,project:root,since:start)
        func json(_ o:[String:Any]) throws -> Data {
            try JSONSerialization.data(withJSONObject:o) + Data([10])
        }
        func call(_ path:String, _ stamp:String) throws -> Data {
            try json(["timestamp":stamp,"type":"event_msg","payload":["type":"item_completed","item":[
                "type":"CommandExecution","id":"test","command":["/bin/zsh","-lc","python test.py"],
                "cwd":path,"exit_code":0,"aggregated_output":"\u{1b}[32mok\u{1b}[0m\ntoken=hidden"]]])
        }
        let event = try call("file:///work/test%20project",time)
        try event.dropLast().write(to:file)
        precondition(codex.poll().isEmpty)
        let handle = try FileHandle(forWritingTo:file)
        try handle.seekToEnd()
        try handle.write(contentsOf:Data([10]))
        try handle.close()
        let list = codex.poll()
        precondition(list.count == 1 && list.first?.command == "python test.py")
        precondition(list.first?.status == "Exit 0" && list.first?.output == "ok\ntoken=••••")
        precondition(codex.poll().isEmpty)
        for row in try [call(root+"2",time),call("file:///work/other",time),call(root,"2020-01-01T00:00:00Z"),
                        json(["type":"message","timestamp":time,"content":"not a shell"])] {
            precondition(codex.parse(row).isEmpty)
        }
        let ag = AgentLog(file,host:.antigravity,project:root,since:start)
        func agEvent(_ i:Int, _ more:[String:Any]) throws -> [AgentCommand] {
            var obj = more
            obj["created_at"] = time; obj["step_index"] = i
            return ag.parse(try json(obj))
        }
        let calls = try agEvent(5,["tool_calls":[["name":"read_file"],["name":"run_command",
            "args":["CommandLine":"python test.py","Cwd":root]]]])
        let unrelated = try agEvent(6,["type":"GENERIC","content":"other"])
        let bg = try agEvent(7,["type":"GENERIC","content":"Tool is running as a background task"])
        let done = try agEvent(9,["type":"SYSTEM_MESSAGE","content":"/task-7 Command exited with code 1\nCommand output:\nfail"])
        precondition(calls.count == 1 && unrelated.isEmpty && bg.first?.status == "Background")
        precondition(done.first?.id == calls.first?.id && done.first?.status == "Exit 1" && done.first?.output == "fail")

        if let node = AgentLog.node {
            let path = dir.appendingPathComponent("session.jsonl.zstd")
            let dsh = AgentLog(path,host:.deepSeek,project:root,since:start)
            let task = Process()
            task.executableURL = URL(fileURLWithPath:node)
            task.arguments = ["-e", """
            const z = require('node:zlib')
            if (!z.zstdCompressSync) process.exit(2)
            const push = (type,data) => require('node:fs').appendFileSync(process.argv[1],
              z.zstdCompressSync(JSON.stringify({type,data,time:Date.now()})+'\\n'))
            push('tool/call',{name:'bash',callId:'abcd',arguments:{command:'python test.py'}})
            push('tool/result',{message:{toolCallId:'other',content:'ignore'}})
            push('tool/result',{message:{toolCallId:'abcd',content:[{text:'ok'}]}})
            """,path.path]
            try task.run()
            task.waitUntilExit()
            if task.terminationStatus == 0 {
                let frame = try Data(contentsOf:path)
                try frame.dropLast().write(to:path)
                let first = dsh.poll()
                precondition(first.count == 1 && first.first?.running == true)
                let out = try FileHandle(forWritingTo:path)
                try out.seekToEnd(); try out.write(contentsOf:frame.suffix(1)); try out.close()
                let last = dsh.poll()
                precondition(last.count == 1 && last.first?.id == first.first?.id && last.first?.output == "ok")
                precondition(dsh.poll().isEmpty)
                print("PASS: DeepSeek split Zstd frames and shell-only pairing")
            }
        }
        var gate = FrontGate()
        gate.enter(10)
        precondition(gate.permits(10,matches:true))
        gate.leave(10)
        for _ in 0..<10 { precondition(!gate.permits(10,matches:true)) }
        gate.enter(11)
        precondition(!gate.permits(11,matches:false) && !gate.permits(10,matches:true))
        gate.leave(11)
        precondition(!gate.permits(10,matches:true))
        gate.enter(10)
        precondition(gate.permits(10,matches:true) && !gate.permits(nil,matches:true))
        var front = StableFront()
        let a = FrontWindow(pid:10,number:100)
        let b = FrontWindow(pid:11,number:200)
        let c = FrontWindow(pid:11,number:201)
        precondition(!front.ready(a, at:0))
        precondition(front.ready(a, at:0.7))
        front.interrupt()
        precondition(!front.ready(a, at:0.8)) // stale workspace
        precondition(!front.ready(b, at:0.9)) // host -> host
        precondition(!front.ready(b, at:1.51))
        front.interrupt()
        precondition(!front.ready(b, at:1.58)) // late Space notification
        precondition(!front.ready(nil, at:1.7))
        precondition(!front.ready(b, at:3))
        precondition(front.ready(b, at:3.8))
        precondition(!front.ready(c, at:3.81)) // same app, another window
        precondition(!front.ready(c, at:4.4))
        precondition(front.ready(c, at:4.5))
        precondition(!front.ready(nil, at:4.51))
        precondition(!front.ready(nil, at:8))
        print("PASS: immediate interruption, host-to-host, rapid changes, window identity, delayed reveal")
        print("PASS: Codex file URLs, split logs, redaction, isolation, Antigravity background calls, stale Space events")
    }
}
