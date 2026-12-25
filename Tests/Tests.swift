import Foundation

@main
struct Tests {
    static let watcher = Watcher()
    static func main() throws {
        let p = Patch(path:"a.ts",before:"a\nx = 1\nb\nc\nd\ne\nf\ng\nz",after:"a\nx = 22\nb\nc\nd\ne\nf\ng\nz\n🌍👩🏾‍💻\n")
        precondition(p.plus == 2 && p.minus == 1)
        let adds = p.rows.filter { $0.kind == .added }
        precondition(adds[0].shown(at:adds[0].start) == "x = ")
        precondition(adds[0].shown(at:adds[0].start + 1) == "x = 2")
        precondition(adds[1].shown(at:p.steps - 1) == "🌍")
        precondition(Patch(path:"",before:"foo\n",after:"foo\r\n").steps == 0)
        precondition(Patch(path:"",before:"x",after:"").minus == 1)
        precondition(Patch(path:"",before:"",after:String(repeating:"test\n",count:2300)).clipped)
        for _ in 0..<300 {
            func sample() -> [String] { (0..<Int.random(in:0...24)).map { _ in String(Int.random(in:0...9)) } }
            let a = sample(), b = sample()
            let p = Patch(path:"x",before:a.joined(separator:"\n"),after:b.joined(separator:"\n"))
            var replay = a
            for row in p.rows.reversed() where row.kind == .removed { precondition(replay.remove(at:row.number-1) == row.text) }
            for row in p.rows where row.kind == .added { replay.insert(row.shown(at:p.steps),at:row.number-1) }
            precondition(replay == b)
        }
        print("PASS: diff, graphemes, bounds, 300 random round trips")
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("KeyflowTest-" + UUID().uuidString)
        try fm.createDirectory(at:dir.appendingPathComponent("node_modules"),withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:dir) }
        func write(_ file:String, _ text:String) throws {
            try text.write(to:dir.appendingPathComponent(file), atomically:true, encoding:.utf8)
        }
        try write("test.swift","let x = 1\n")
        let ready = DispatchSemaphore(value:0), changed = DispatchSemaphore(value:0)
        var events = [Patch]()
        watcher.start(dir, status:{ state in print(state); ready.signal() },output: { patch in
            print(patch.path,patch.plus,patch.minus)
            events.append(patch)
            changed.signal()
        })
        precondition(ready.wait(timeout:.now()+4) == .success)
        try write("node_modules/skip.js","skip")
        try write(".hidden.ts","skip")
        try write("test.swift","let x = 2\n")
        try write("新建.ts","const greet = '你好'")
        guard changed.wait(timeout:.now()+5) == .success, changed.wait(timeout:.now()+5) == .success else {
            print("FAIL: FSEvents timeout")
            exit(1)
        }
        try fm.removeItem(at:dir.appendingPathComponent("test.swift"))
        guard changed.wait(timeout:.now()+5) == .success else { print("FAIL: delete timeout"); exit(1) }
        Thread.sleep(forTimeInterval:0.35)
        precondition(events.count == 3 && events.contains { $0.path == "test.swift" && $0.minus == 1 && $0.plus == 1 })
        precondition(events.last?.plus == 0 && events.last?.minus == 1)
        precondition(events.contains { $0.path == "新建.ts" })
        print("PASS: directory snapshot, atomic write, create, delete, exclusions")
    }
}
