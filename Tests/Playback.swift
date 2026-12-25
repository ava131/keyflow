import AppKit

@main
struct PlaybackTests {
    static func waitFor(_ condition: () -> Bool) {
        let timeout = Date().addingTimeInterval(5)
        while !condition() && Date() < timeout {
            RunLoop.main.run(until:Date().addingTimeInterval(0.02))
        }
        precondition(condition())
    }

    static let player = Player()
    static func main() throws {
        for app in HostApp.clients {
            precondition(HostApp.aiApps.includes(app.id))
            precondition(app.includes(app.id))
        }
        precondition(!HostApp.aiApps.includes("com.apple.finder"))
        precondition(!HostApp.aiApps.includes(nil))
        precondition(!HostApp.codex.includes(HostApp.deepSeek.id))
        print("PASS: desktop client group and individual host matching")
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("Keyflow-" + UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        player.watch(folder)
        waitFor { player.status == .watching }
        player.speed = 0.5
        player.demo()
        try "print('Hello')".write(to:folder.appendingPathComponent("hello.py"),atomically:true,encoding:.utf8)
        waitFor { player.patch?.path == "hello.py" }
        precondition(!player.showingDemo && player.folder == folder)
        player.toggle()
        let old = player.step
        player.demo()
        player.skip()
        precondition(player.paused && player.patch?.path == "hello.py" && player.step == old)
        player.toggle()
        player.skip()
        player.speed = 4
        player.demo()
        waitFor { !player.showingDemo }
        precondition(player.patch?.path == "hello.py" && player.status == .watching)
        print("PASS: edits preempt demo, pause state restored, automatic return to original file")
        try "print(42)".write(to:folder.appendingPathComponent("hello.py"),atomically:true,encoding:.utf8)
        waitFor { player.activity.edits.count == 2 }
        let history = player.activity
        precondition(history.files(in:folder.path).count == 1)
        let versions = history.versions(in:folder.path,path:"hello.py")
        precondition(versions.first?.patch.after == "print(42)")
        precondition(versions.last?.patch.after == "print('Hello')")
        let first = versions.last!.patch
        player.replay(first)
        precondition(player.patch?.after == first.after)
        history.clear(folder.path)
        precondition(history.files(in:folder.path).isEmpty)
        print("PASS: grouped edit history, version selection and playback")
        let second = fm.temporaryDirectory.appendingPathComponent("Keyflow-B-" + UUID().uuidString)
        try fm.createDirectory(at:second,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:second) }
        player.follow(folder,background:[second,folder])
        waitFor { player.monitored[second.path] == .watching }
        precondition(player.monitored.count == 2)
        player.play(first)
        player.toggle()
        let held = player.step
        let file = second.appendingPathComponent("hello.py")
        try "print(20)".write(to:file,atomically:true,encoding:.utf8)
        waitFor { history.unreadCounts[second.path] == 1 }
        try "print(21)".write(to:file,atomically:true,encoding:.utf8)
        waitFor { history.unreadCounts[second.path] == 2 }
        precondition(player.paused && player.step == held && player.patch?.after == first.after)
        player.review(second.path)
        precondition(player.reviewing == second.path && player.patch?.after == "print(20)")
        precondition(history.unreadCounts[second.path] == 1 && player.folder?.path == folder.path)
        player.returnToLive()
        precondition(player.paused && player.step == held && player.patch?.after == first.after)
        player.review(second.path)
        precondition(player.patch?.after == "print(21)" && history.unreadCounts.isEmpty)
        player.skip()
        precondition(player.reviewing == nil && player.paused && player.patch?.after == first.after)
        try "print(22)".write(to:file,atomically:true,encoding:.utf8)
        waitFor { history.unreadCounts[second.path] == 1 }
        player.follow(second,background:[folder])
        precondition(player.patch?.after == "print(22)" && history.unreadCounts.isEmpty)
        try "print(99)".write(to:folder.appendingPathComponent("hello.py"),atomically:true,encoding:.utf8)
        waitFor { history.unreadCounts[folder.path] == 1 }
        precondition(player.folder?.path == second.path && player.patch?.after == "print(22)")
        history.clear(folder.path)
        precondition(history.unreadCounts.isEmpty)
        player.automatic = false
        player.follow(folder,background:[second])
        precondition(player.monitored.count == 1 && player.monitored[folder.path] == .watching)
        print("PASS: two live watchers, unread replay and interruption, paused foreground, focus swap, manual mode")
        let console = player.console
        console.command = "echo ready; sleep 0.5; echo done >&2; exit 7"
        console.start(in:folder)
        waitFor { console.output.hasSuffix("ready\n") }
        precondition(console.running)
        waitFor { !console.running }
        precondition(console.output.hasSuffix("ready\ndone\n") && console.result.hasPrefix("Exit 7"))
        print("PASS: streaming stdout, stderr and non-zero exit")

    }
}
