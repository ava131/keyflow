import Foundation
import SQLite3
import AppKit

/// Read local project metadata only. App file formats can change, so missing
/// fields leave the current project unchanged.
final class ProjectResolver {
    private let home: URL
    private var dshCache: [URL: (Date, Double, String)] = [:]
    private var lastLocalRoute: String?
    private var selected: [String: String] = [:]
    private var session: [String: String] = [:]
    private var choice: [String: String] = [:]

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    private func row(_ file: String, _ sql: String) -> [String]? {
        rows(file, sql).first
    }

    private func rows(_ file: String, _ sql: String, _ value: String? = nil) -> [[String]] {
        let path = home.appendingPathComponent(file)
        let live = FileManager.default.fileExists(atPath:path.path + "-wal")
        // Without a WAL, immutable mode avoids creating sidecar files.
        let uri = path.absoluteString + (live ? "?mode=ro" : "?mode=ro&immutable=1")
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { return [] }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        if let value {
            sqlite3_bind_text(stmt, 1, value, -1, unsafeBitCast(-1, to:sqlite3_destructor_type.self))
        }
        var result = [[String]]()
        while sqlite3_step(stmt) == SQLITE_ROW {
            result.append((0..<sqlite3_column_count(stmt)).map { col in
                sqlite3_column_text(stmt, col).map { String(cString:$0) } ?? ""
            })
        }
        return result
    }

    private var dshFolders: [String:URL] = [:]

    func commandFiles(project: String) -> [URL:HostApp] {
        var result = [URL:HostApp]()
        let fm = FileManager.default
        func add(_ url:URL, _ host:HostApp, under dir:String) {
            let resolved = url.resolvingSymlinksInPath()
            let base = home.appendingPathComponent(dir).resolvingSymlinksInPath()
            guard resolved.path.hasPrefix(base.path + "/"),
                  (try? resolved.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true else { return }
            result[resolved] = host
        }
        for r in rows(".codex/state_5.sqlite", """
            SELECT rollout_path FROM threads WHERE archived=0 AND cwd=? AND source IN ('vscode','cli')
            ORDER BY updated_at_ms DESC LIMIT 6
            """,project) where r[0].hasSuffix(".jsonl") {
            add(URL(fileURLWithPath:r[0]),.codex,under:".codex/sessions")
        }
        for r in rows(".gemini/antigravity/conversation_summaries.db", """
            SELECT conversation_id,workspace_uris FROM conversation_summaries
            WHERE nesting_depth=0 ORDER BY last_user_input_time DESC LIMIT 64
            """) {
            guard UUID(uuidString:r[0]) != nil,
                  let uris = try? JSONDecoder().decode([String].self,from:Data(r[1].utf8)),
                  uris.contains(where:{ URL(string:$0)?.standardizedFileURL.path == project }) else { continue }
            let dir = home.appendingPathComponent(".gemini/antigravity/brain/" + r[0] + "/.system_generated/logs")
            for name in ["transcript_full.jsonl","transcript.jsonl"] where fm.fileExists(atPath:dir.appendingPathComponent(name).path) {
                add(dir.appendingPathComponent(name),.antigravity,under:".gemini/antigravity/brain")
                break
            }
        }
        _ = deepSeek()
        let ids = dshCache.filter { $0.value.2 == project }.sorted { $0.value.1 > $1.value.1 }
            .prefix(6).map { $0.key.deletingPathExtension().lastPathComponent }
        if ids.contains(where:{ dshFolders[$0] == nil }) {
            let base = home.appendingPathComponent(".dsh/sessions")
            for root in (try? fm.contentsOfDirectory(at:base,includingPropertiesForKeys:nil)) ?? [] {
                for id in ids {
                    let folder = root.appendingPathComponent(id)
                    if fm.fileExists(atPath:folder.path) { dshFolders[id] = folder }
                }
            }
        }
        for id in ids {
            guard let folder = dshFolders[id] else { continue }
            for name in ["session.v4.jsonl.zstd","session.v3.jsonl.zstd","session.jsonl.zstd"] {
                let file = folder.appendingPathComponent(name)
                if fm.fileExists(atPath:file.path) {
                    add(file,.deepSeek,under:".dsh/sessions")
                    break
                }
            }
        }
        return result
    }

    private func json(_ name: String) -> [String:Any]? {
        guard let data = try? Data(contentsOf:home.appendingPathComponent(name), options:.mappedIfSafe),
              data.count < 12_000_000 else { return nil }
        return try? JSONSerialization.jsonObject(with:data) as? [String:Any]
    }

    // Desktop stores its visible local conversation separately from the
    // recency index. Completion of a background turn must not change focus.
    private func codexRoute() -> String? {
        let records = rows(".codex/.codex-global-state.sqlite",
            "SELECT value FROM settings WHERE key='desktop-last-route-v1' LIMIT 2")
        guard records.count == 1,
              let json = try? JSONSerialization.jsonObject(with:Data(records[0][0].utf8)) as? [String:Any],
              let path = json["route"] as? String,
              let components = URLComponents(string:path)?.path.split(separator:"/"),
              components.count == 2, components[0] == "local",
              UUID(uuidString:String(components[1])) != nil else { return nil }
        return rows(".codex/state_5.sqlite",
            "SELECT cwd FROM threads WHERE id=? AND archived=0 LIMIT 1",String(components[1])).first?.first
    }

    // Discover only recently used projects, never the entire sidebar.
    func recent(_ id:String, since:Date) -> [URL] {
        let cutoff = since.timeIntervalSince1970
        var paths: [String] = []
        switch id {
        case HostApp.codex.id:
            paths = rows(".codex/state_5.sqlite", """
                SELECT cwd FROM threads WHERE archived=0 AND source IN ('vscode','cli')
                AND originator='Codex Desktop' AND updated_at_ms >= CAST(? AS INTEGER)
                GROUP BY cwd ORDER BY MAX(updated_at_ms) DESC LIMIT 6
                """,String(Int64(cutoff*1000))).map { $0[0] }
        case HostApp.deepSeek.id:
            _ = deepSeek()
            paths = dshCache.values.filter { $0.1 >= cutoff*1000 }
                .sorted { $0.1 > $1.1 }.map { $0.2 }
        case HostApp.antigravity.id:
            let records = rows(".gemini/antigravity/conversation_summaries.db", """
                SELECT workspace_uris,strftime('%s',last_user_input_time) FROM conversation_summaries
                WHERE nesting_depth=0 ORDER BY last_user_input_time DESC LIMIT 32
                """)
            for r in records {
                guard let stamp = Double(r[1]), stamp >= cutoff,
                      let uris = try? JSONDecoder().decode([String].self,from:Data(r[0].utf8)),
                      let first = uris.first, let url = URL(string:first), url.isFileURL else { continue }
                paths.append(url.path)
            }
        default: break
        }
        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }.prefix(6).compactMap { directory($0) }
    }

    private func codexSelection() -> String? {
        guard let d = json(".codex/.codex-global-state.json") else { return nil }
        if let path = (d["active-workspace-roots"] as? [String])?.first { return path }
        let ids = d.compactMap { key, value in
            key.hasPrefix("electron-owner-value:selected-project:") ? (value as? [String:Any])?["projectId"] as? String : nil
        }
        guard ids.count == 1, let id = ids.first,
              let item = (d["local-projects"] as? [String:[String:Any]])?[id] else { return nil }
        return (item["rootPaths"] as? [String])?.first
    }

    private func agySelection() -> String? {
        guard let prefs = json("Library/Application Support/Antigravity/app_storage.json"),
              let id = prefs["new-convo-last-selected-project"] as? String, UUID(uuidString:id) != nil,
              let project = json(".gemini/config/projects/" + id + ".json"),
              let resources = (project["projectResources"] as? [String:Any])?["resources"] as? [[String:Any]] else { return nil }
        for resource in resources {
            for value in resource.values {
                if let raw = (value as? [String:Any])?["folderUri"] as? String,
                   let url = URL(string:raw), url.isFileURL { return url.path }
            }
        }
        return nil
    }

    private struct RecordFile: Decodable {
        struct Record: Decodable {
            struct Identity: Decodable { let cwd: String }
            struct Rows: Decodable {
                struct Metadata: Decodable {
                    struct Value: Decodable { let lastPromptAt: Double? }
                    let val: Value
                }
                let sessionListMetadata: Metadata
            }
            let identity: Identity
            let rows: Rows
        }
        let record: Record
    }

    private func deepSeek() -> String? {
        let dir = home.appendingPathComponent(".dsh/storages/session_projcache/sessions")
        guard let files = try? FileManager.default.contentsOfDirectory(at:dir, includingPropertiesForKeys:[.contentModificationDateKey,.fileSizeKey,.isRegularFileKey]) else { return nil }
        var latest: (Double, String)?
        for file in files where file.pathExtension == "json" {
            guard let attrs = try? file.resourceValues(forKeys:[.contentModificationDateKey,.fileSizeKey,.isRegularFileKey]),
                  attrs.isRegularFile == true, let date = attrs.contentModificationDate, (attrs.fileSize ?? 0) < 8_000_000 else { continue }
            if dshCache[file]?.0 != date {
                guard let data = try? Data(contentsOf:file),
                      let r = try? JSONDecoder().decode(RecordFile.self, from:data).record else { continue }
                dshCache[file] = (date, r.rows.sessionListMetadata.val.lastPromptAt ?? 0, r.identity.cwd)
            }
            if let (_,stamp,path) = dshCache[file], stamp > (latest?.0 ?? 0) { latest = (stamp,path) }
        }
        return latest?.1
    }

    func resolve(_ id: String) -> URL? {
        var pick: String?
        var path: String?
        var stamp: String?
        switch id {
        case HostApp.codex.id:
            if let route = codexRoute(), let root = directory(route) {
                lastLocalRoute = route
                choice[id] = route
                return root
            }
            // A temporary SQLite lock or an unbound tab is not a request to
            // bring the most recently updated background conversation forward.
            if let lastLocalRoute, let root = directory(lastLocalRoute) { return root }
            let r = row(".codex/state_5.sqlite", """
                SELECT cwd,recency_at_ms FROM threads WHERE archived=0 AND source IN ('vscode','cli')
                AND originator='Codex Desktop' ORDER BY recency_at_ms DESC LIMIT 1
                """)
            path = r?.first
            stamp = r?.last
            pick = codexSelection()
        case HostApp.antigravity.id:
            let r = row(".gemini/antigravity/conversation_summaries.db", """
                SELECT workspace_uris,last_user_input_time FROM conversation_summaries
                WHERE nesting_depth=0 ORDER BY last_user_input_time DESC LIMIT 1
                """)
            if let text = r?.first, let first = (try? JSONDecoder().decode([String].self,from:Data(text.utf8)))?.first,
               let url = URL(string:first), url.isFileURL { path = url.path }
            stamp = r?.last
            pick = agySelection()
        case HostApp.deepSeek.id:
            path = deepSeek()
        default: return nil
        }
        let signal = (path ?? "") + (stamp ?? "")
        if choice[id] == nil || (path != nil && signal != session[id]) { choice[id] = path ?? pick }
        else if let pick, let last = selected[id], last != pick { choice[id] = pick }
        if let pick { selected[id] = pick }
        if path != nil { session[id] = signal }
        return choice[id].flatMap(directory)
    }

    private func directory(_ raw:String) -> URL? {
        guard raw.hasPrefix("/") else { return nil }
        let url = URL(fileURLWithPath:raw).resolvingSymlinksInPath().standardizedFileURL
        let fm = FileManager.default
        var directory: ObjCBool = false
        guard url.pathComponents.count >= 3, url.path != home.path,
              !url.pathComponents.contains(where: { $0.hasPrefix(".") && $0 != ".worktrees" }),
              !url.path.hasPrefix(home.path + "/Library/"),
              fm.fileExists(atPath:url.path, isDirectory:&directory), directory.boolValue,
              fm.isReadableFile(atPath:url.path) else { return nil }
        return url
    }
}

final class ProjectFollower {
    private let resolver = ProjectResolver()
    private let worker = DispatchQueue(label:"keyflow.project", qos:.utility)
    private var timer: Timer?
    private var busy = false
    private weak var player: Player?
    private var requested = false
    private var revision = 0
    private var previousHosts = Set<String>()
    private var backgrounds = [String:[URL]]()
    private var nextLookup = Date.distantPast

    func start(_ player: Player) {
        self.player = player
        let t = Timer(timeInterval:0.65, repeats:true) { [weak self] _ in self?.check() }
        RunLoop.main.add(t, forMode:.common)
        timer = t
        check()
    }

    func reset() {
        revision += 1
        backgrounds.removeAll()
        nextLookup = .distantPast
        check()
    }

    func check() {
        guard let player, player.automatic, player.window?.attachedSheet == nil else { return }
        if busy { requested = true; return }
        let workspace = NSWorkspace.shared
        let front = workspace.frontmostApplication?.bundleIdentifier
        let running = Set(workspace.runningApplications.compactMap { $0.bundleIdentifier })
        let ids = HostApp.clients.map { $0.id }.filter { running.contains($0) && player.host?.includes($0) != false }
        let active = ids.first { $0 == front }
        let lookup = Date() >= nextLookup || Set(ids) != previousHosts
        guard lookup || active != nil else { return }
        let token = revision
        busy = true
        worker.async { [self] in
            let focus = active.flatMap(resolver.resolve)
            var recent = [String:[URL]]()
            if lookup {
                let since = Date().addingTimeInterval(-3600)
                for id in ids { recent[id] = resolver.recent(id,since:since) }
            }
            let snapshot = recent
            DispatchQueue.main.async { [self] in
                busy = false
                defer { if requested { requested = false; check() } }
                guard token == revision, player.automatic, player.window?.attachedSheet == nil else { return }
                if lookup {
                    previousHosts = Set(ids)
                    backgrounds = snapshot
                    nextLookup = Date().addingTimeInterval(3)
                }
                let same = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == front
                let target = (same ? focus : nil) ?? player.folder
                let order = ids.sorted { $0 == active && $1 != active }
                // Give each running client a slot before taking a second project.
                let others = (0..<6).flatMap { i in
                    order.compactMap { id -> URL? in
                        guard let list = backgrounds[id], i < list.count else { return nil }
                        return list[i]
                    }
                }
                if let target = target ?? others.first {
                    player.follow(target, background:others)
                }
            }
        }
    }
}
