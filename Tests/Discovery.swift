import Foundation
import SQLite3

@main
struct DiscoveryTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("KF-" + UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        func directory(_ path:String) throws -> URL {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at:url,withIntermediateDirectories:true)
            return url
        }
        let one = try directory("Projects/One")
        let two = try directory("Projects/Second Project")
        let resolver = ProjectResolver(home:root)
        func sql(_ path: String, _ statement: String) {
            var db: OpaquePointer?
            precondition(sqlite3_open(path,&db) == SQLITE_OK)
            defer { sqlite3_close(db) }
            precondition(sqlite3_exec(db,statement,nil,nil,nil) == SQLITE_OK)
        }
        let c = try directory(".codex").appendingPathComponent("state_5.sqlite")
        sql(c.path, """
            CREATE TABLE threads(cwd,recency_at_ms,archived,source,originator);
            INSERT INTO threads VALUES ('\(one.path)',1,0,'vscode','Codex Desktop');
            INSERT INTO threads VALUES ('\(two.path)',3,1,'vscode','Codex Desktop');
            """)
        precondition(resolver.resolve(HostApp.codex.id)?.lastPathComponent == "One")
        sql(c.path,"INSERT INTO threads VALUES ('\(two.path)',2,0,'vscode','Codex Desktop')")
        precondition(resolver.resolve(HostApp.codex.id)?.lastPathComponent == "Second Project")
        // Two open Codex conversations can point at different folders.
        let state = c.deletingLastPathComponent().appendingPathComponent(".codex-global-state.json")
        func select(_ dir:URL) throws {
            try JSONSerialization.data(withJSONObject:["active-workspace-roots":[dir.path]]).write(to:state)
        }
        try select(two)
        precondition(resolver.resolve(HostApp.codex.id)?.path == two.path)
        try select(one)
        precondition(resolver.resolve(HostApp.codex.id)?.path == one.path)
        sql(c.path,"UPDATE threads SET recency_at_ms=4 WHERE cwd='\(two.path)' AND archived=0")
        precondition(resolver.resolve(HostApp.codex.id)?.path == two.path)
        // Two sessions with the same cwd both contribute command events.
        let folder = try directory(".codex/sessions")
        sql(c.path,"ALTER TABLE threads ADD COLUMN rollout_path; ALTER TABLE threads ADD COLUMN updated_at_ms")
        for i in 1...2 {
            let log = folder.appendingPathComponent("thread-\(i).jsonl")
            try Data().write(to:log)
            sql(c.path,"INSERT INTO threads VALUES ('\(one.path)',\(i+4),0,'vscode','Codex Desktop','\(log.path)',\(i))")
        }
        precondition(resolver.resolve(HostApp.codex.id)?.path == one.path)
        precondition(resolver.commandFiles(project:one.path).count == 2)
        precondition(resolver.commandFiles(project:two.path).isEmpty)
        print("PASS: Codex project selection, newer conversation activity and shared-folder commands")
        let routeDB = c.deletingLastPathComponent().appendingPathComponent(".codex-global-state.sqlite")
        let firstID = UUID().uuidString
        let secondID = UUID().uuidString
        sql(c.path,"""
            ALTER TABLE threads ADD COLUMN id;
            UPDATE threads SET id='\(firstID)', updated_at_ms=12000 WHERE cwd='\(one.path)';
            UPDATE threads SET id='\(secondID)', updated_at_ms=15000 WHERE cwd='\(two.path)' AND archived=0;
            """)
        sql(routeDB.path,"""
            CREATE TABLE settings(key,value);
            INSERT INTO settings VALUES ('desktop-last-route-v1','{"route":"/local/\(firstID)"}');
            """)
        precondition(resolver.resolve(HostApp.codex.id)?.path == one.path)
        sql(c.path,"UPDATE threads SET recency_at_ms=1000 WHERE id='\(secondID)'")
        precondition(resolver.resolve(HostApp.codex.id)?.path == one.path)
        sql(routeDB.path,"UPDATE settings SET value='{\"route\":\"/local/\(secondID)\"}'")
        precondition(resolver.resolve(HostApp.codex.id)?.path == two.path)
        sql(routeDB.path,"DELETE FROM settings")
        sql(c.path,"UPDATE threads SET recency_at_ms=2000 WHERE id='\(firstID)'")
        precondition(resolver.resolve(HostApp.codex.id)?.path == two.path)
        let projects = resolver.recent(HostApp.codex.id,since:Date(timeIntervalSince1970:10))
        precondition(projects.map { $0.path } == [two.path,one.path])
        print("PASS: Codex route wins over background recency, multiple recent projects")
        let a = try directory(".gemini/antigravity").appendingPathComponent("conversation_summaries.db")
        sql(a.path, """
            CREATE TABLE conversation_summaries(workspace_uris,last_user_input_time,nesting_depth);
            INSERT INTO conversation_summaries VALUES ('["\(two.absoluteString)"]',1,0);
            INSERT INTO conversation_summaries VALUES ('["\(one.absoluteString)"]',3,1);
            """)
        precondition(resolver.resolve(HostApp.antigravity.id)?.lastPathComponent == "Second Project")
        let d = try directory(".dsh/storages/session_projcache/sessions")
        for (index,dir) in [one,two].enumerated() {
            let record: [String:Any] = ["identity":["cwd":dir.path],
                "rows":["sessionListMetadata":["val":["lastPromptAt":index+1]]]]
            try JSONSerialization.data(withJSONObject:["record":record]).write(to:d.appendingPathComponent("\(index).json"))
        }
        precondition(resolver.resolve(HostApp.deepSeek.id)?.lastPathComponent == "Second Project")
        precondition(resolver.resolve("com.apple.finder") == nil)
        print("PASS: Codex switch, Antigravity file URL, DeepSeek prompt time, inactive hosts")
    }
}
