import Foundation
import CoreServices

enum WatchStatus: String {
    case idle = "Ready", demo = "Demo", scanning = "Scanning"
    case watching = "Watching", limited = "Partial"
    case unreadable = "Unavailable", failed = "Offline", moved = "Folder moved"

    var warning: Bool { [.limited, .unreadable, .failed, .moved].contains(self) }

    var comment: String {
        switch self {
        case .idle, .demo: return "Open a folder to start"
        case .scanning: return "Reading project files…"
        case .watching: return "Waiting for file changes"
        case .limited: return "Some files skipped · try a smaller folder"
        case .unreadable: return "Choose a readable folder"
        case .failed: return "Could not start watching"
        case .moved: return "Choose the folder again"
        }
    }
}

// One observer per project. All mutable watcher state lives on this serial queue.
final class Watcher {
    private let queue = DispatchQueue(label: "local.keyflow.files", qos: .utility)
    private var stream: FSEventStreamRef?
    private var root = ""
    private var cache = [String:String]()
    private var bytes = 0
    private var limited = false
    private var pending = Set<String>()
    private var scheduled = false
    private var generation = 0
    private var output: ((Patch) -> Void)?
    private var status: ((WatchStatus) -> Void)?
    private let ignored: Set<String> = ["node_modules","target","build","dist","vendor","DerivedData","Pods","coverage","__pycache__","venv","out","bower_components","Carthage"]
    private let extensions = Set("js jsx mjs cjs ts tsx mts cts vue svelte astro css scss sass less html htm xml svg md mdx py pyw pyi rb rs go swift c cpp cxx cc h hpp cu cuh m mm java kt kts scala dart lua sql sh zsh bash fish php cs fs fsx ex exs erl clj hs jl r pl zig nim elm groovy gradle cmake toml yaml yml json jsonc graphql proto tex typ tf vuex sol v sv vhd ps1 asm wat gd".split(separator: " ").map(String.init))
    private let fm = FileManager.default
    private let maxBytes = 32 * 1024 * 1024
    private let maxFiles = 12_000

    // FSEvents reports physical paths, including /private even where URL omits it.
    private func canonical(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString:resolved)
    }

    // Retain the observer through stream invalidation on its callback queue.
    func stop() {
        queue.async { [self] in reset() }
    }

    private func reset() {
        generation += 1
        if let s = stream {
            FSEventStreamStop(s)
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
            stream = nil
        }
        cache.removeAll()
        pending.removeAll()
        bytes = 0
        scheduled = false
        limited = false
        output = nil
        status = nil
    }

    func start(_ url: URL, status: @escaping (WatchStatus) -> Void, output: @escaping (Patch) -> Void) {
        queue.async { [self] in
            reset()
            self.output = output
            self.status = status
            root = canonical(url.path) ?? url.path
            guard root != "/", fm.isReadableFile(atPath:root) else { status(.unreadable); return }
            var ctx = FSEventStreamContext(version:0, info:Unmanaged.passUnretained(self).toOpaque(), retain:nil, release:nil, copyDescription:nil)
            let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot)
            guard let s = FSEventStreamCreate(nil, { _, info, count, paths, flags, _ in
                guard let info else { return }
                let watcher = Unmanaged<Watcher>.fromOpaque(info).takeUnretainedValue()
                let strings = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
                for i in 0..<count { watcher.event(String(cString:strings[i]), flags[i]) }
            }, &ctx, [root] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.09, flags) else {
                status(.failed); return
            }
            FSEventStreamSetDispatchQueue(s, queue)
            guard FSEventStreamStart(s) else {
                FSEventStreamInvalidate(s); FSEventStreamRelease(s); status(.failed); return
            }
            stream = s
            scan(initial:true)
            status(limited ? .limited : .watching)
        }
    }

    private func eligible(_ relative: String) -> Bool {
        let parts = relative.split(separator:"/")
        guard let last = parts.last, !parts.contains(where: { $0.hasPrefix(".") || ignored.contains(String($0)) }) else { return false }
        let name = String(last)
        guard !name.contains(".min."), !name.hasSuffix("-lock.json"), name != "pnpm-lock.yaml" else { return false }
        return ["Makefile","Dockerfile","CMakeLists.txt"].contains(name) || extensions.contains((name as NSString).pathExtension.lowercased())
    }

    private func scan(initial: Bool) {
        guard let entries = fm.enumerator(at:URL(fileURLWithPath:root), includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey], options:[.skipsHiddenFiles,.skipsPackageDescendants]) else { limited = true; return }
        var seen = Set<String>()
        for case let item as URL in entries {
            let values = try? item.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            if values?.isSymbolicLink == true || ignored.contains(item.lastPathComponent) { entries.skipDescendants(); continue }
            if values?.isDirectory == true { continue }
            let rel = String(item.path.dropFirst(root.count+1))
            guard eligible(rel) else { continue }
            seen.insert(rel)
            read(rel, initial:initial)
            if limited && initial { break }
        }
        if !initial {
            for rel in Set(cache.keys).subtracting(seen) { read(rel, initial:false) }
        }
    }

    private func event(_ path:String, _ flags:FSEventStreamEventFlags) {
        if flags & UInt32(kFSEventStreamEventFlagRootChanged) != 0 { status?(.moved); return }
        if flags & UInt32(kFSEventStreamEventFlagMustScanSubDirs) != 0 { scan(initial:false); return }
        guard path.hasPrefix(root + "/") else { return }
        let rel = String(path.dropFirst(root.count+1))
        guard eligible(rel) else { return }
        pending.insert(rel)
        guard !scheduled else { return }
        scheduled = true
        let token = generation
        queue.asyncAfter(deadline:.now() + 0.1) { [self] in
            guard token == generation else { return }
            scheduled = false
            let batch = pending.sorted()
            pending.removeAll()
            for name in batch { read(name, initial:false) }
        }
    }

    private func read(_ rel:String, initial:Bool) {
        let path = root + "/" + rel
        let old = cache[rel]
        var next: String?
        if fm.fileExists(atPath:path) {
            guard let attrs = try? fm.attributesOfItem(atPath:path), attrs[.type] as? FileAttributeType == .typeRegular,
                  let size = attrs[.size] as? Int, size <= 256 * 1024,
                  canonical(path) == path,
                  let data = fm.contents(atPath:path), data.count <= 256 * 1024, !data.contains(0),
                  let s = String(data:data,encoding:.utf8) else { return }
            next = s
        }
        if old == next { return }
        let newSize = bytes - (old?.utf8.count ?? 0) + (next?.utf8.count ?? 0)
        guard newSize <= maxBytes, old != nil || cache.count < maxFiles else {
            if !limited { limited = true; status?(.limited) }
            return
        }
        cache[rel] = next
        bytes = newSize
        if !initial {
            let patch = Patch(path:rel,before:old ?? "",after:next ?? "")
            if patch.steps > 0 { output?(patch) }
        }
    }
}
