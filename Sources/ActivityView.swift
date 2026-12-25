import SwiftUI

private let green = Theme.mint
private let ink = Theme.canvas
private let surface = Theme.chrome
private let secondary = Theme.muted

struct ActivityView: View {
    @ObservedObject var player: Player
    @ObservedObject var activity: Activity
    @ObservedObject var feed: AgentFeed
    @State private var tab = 0
    @State private var archive = ""

    private var project: String { archive.isEmpty ? player.folder?.path ?? "" : archive }
    private var projects: [String] {
        Set(activity.edits.map(\.project)).union(player.monitored.keys).sorted()
    }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Picker("View",selection:$tab) {
                    Text("Files").tag(0)
                    Text("AI").tag(2)
                    Text("Run").tag(1)
                }.pickerStyle(.segmented).labelsHidden().frame(width:198)
                Divider().frame(height:18)
                Image(systemName:"folder").foregroundStyle(green)
                if tab == 0 {
                    Menu {
                        Button("Current project") { archive = "" }
                        ForEach(projects,id:\.self) { path in
                            let count = activity.unreadCounts[path] ?? 0
                            Button(count == 0 ? path : "\(count) unread · " + path) { archive = path }
                        }
                    } label: {
                        Text(project.isEmpty ? "No project" : project).lineLimit(1).truncationMode(.head)
                    }.menuStyle(.borderlessButton).help("View a project from this session")
                } else {
                    Text(player.folder?.path ?? "No project").lineLimit(1).truncationMode(.head)
                }
                Spacer(minLength:6)
                if tab == 0 {
                    if let count = activity.unreadCounts[project] {
                        Button("Replay \(count) unread") { player.review(project) }
                    }
                    Button("Clear") { activity.clear(project); archive = "" }
                        .disabled(activity.files(in:project).isEmpty).help("Clear this project’s in-memory history")
                }
            }.padding(.horizontal,16).frame(height:52).background(surface)
            Divider()
            if tab == 0 {
                FileBrowser(activity:activity,project:project) { patch in
                    player.review(project,patch:patch)
                }.id(project)
            } else if tab == 2 {
                AgentView(feed:feed)
            } else {
                RunView(console:player.console, folder:player.folder)
            }
        }.background(ink).tint(green)
         .onAppear { if feed.showAI { tab = 2; feed.showAI = false } }
         .onChange(of: feed.showAI) { requested in
             if requested { tab = 2; feed.showAI = false }
         }
    }
}

private struct FileBrowser: View {
    @ObservedObject var activity: Activity
    let project: String
    let replay: (Patch) -> Void
    @State private var selected: String?
    @State private var version: UUID?
    @State private var total: Patch?

    private func diffWidth(_ patch: Patch) -> CGFloat {
        let units = patch.rows.map { row in
            row.text.unicodeScalars.reduce(0) { sum, c in
                sum + (c.value == 9 ? 4 : c.isASCII ? 1 : 2)
            }
        }.max() ?? 0
        return CGFloat(units) * 8 + 112
    }

    private func load(_ file: String) {
        selected = file
        version = nil
        let history = activity.versions(in:project,path:file)
        guard let start = history.last, let end = history.first else { total = nil; return }
        total = history.count == 1 ? end.patch : Patch(path:file,before:start.patch.before,after:end.patch.after)
    }

    var body: some View {
        let files = activity.files(in:project)
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                Text("Changed files · \(files.count)").font(.headline).padding(14)
                ScrollView {
                    LazyVStack(spacing:3) {
                        ForEach(files) { file in
                            let path = file.patch.path
                            Button {
                                load(path)
                                activity.markRead(project,file:path,version:nil)
                                if let total, total.steps > 0 { replay(total) }
                                else { replay(file.patch) }
                            } label: {
                                HStack(spacing:8) {
                                    Image(systemName:"doc.text").foregroundStyle(selected == path ? green : secondary)
                                    VStack(alignment:.leading, spacing:4) {
                                        Text((path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                                        Text(path).font(.caption).lineLimit(1).truncationMode(.head).foregroundStyle(secondary)
                                    }
                                    Spacer()
                                    Image(systemName:"play.fill").font(.caption2).foregroundStyle(secondary)
                                }.padding(10).contentShape(Rectangle())
                                 .background(RoundedRectangle(cornerRadius:7).fill(selected == path ? green.opacity(0.11) : Color.clear))
                            }.buttonStyle(.plain).help("Replay " + path)
                        }
                    }.padding(.horizontal,6)
                }
                Text("This session · up to 160 edits").font(.caption).foregroundStyle(secondary).padding(12)
            }.frame(width:215).background(surface.opacity(0.7))
            Divider()
            if let selected, let total, !files.isEmpty {
                let records = activity.versions(in:project,path:selected)
                let patch = records.first(where:{ $0.id == version })?.patch ?? total
                VStack(alignment:.leading,spacing:0) {
                    HStack {
                        Text(selected).lineLimit(1).truncationMode(.middle).font(.system(size:13,weight:.medium,design:.monospaced))
                        Spacer()
                        Text("+\(patch.plus)").foregroundStyle(green)
                        Text("−\(patch.minus)").foregroundStyle(Theme.deletion)
                        Button("Replay") {
                            activity.markRead(project,file:selected,version:version)
                            replay(patch)
                        }.disabled(patch.steps == 0)
                    }.padding(.horizontal,16).frame(height:42)
                    HStack {
                        Picker("Revision",selection:$version) {
                            Text(records.count == 1 ? "All changes · 1 save" : "All changes · \(records.count) saves").tag(nil as UUID?)
                            ForEach(records) { edit in
                                Text(edit.time.formatted(date:.omitted,time:.standard) + "   +\(edit.patch.plus)  −\(edit.patch.minus)").tag(Optional(edit.id))
                            }
                        }.labelsHidden().frame(maxWidth:220)
                        if patch.clipped { Text("Preview truncated").foregroundStyle(Theme.warning) }
                        Spacer()
                    }.padding(.horizontal,16).padding(.bottom,12)
                    Divider()
                    if patch.steps > 0 {
                        GeometryReader { geo in
                            let width = max(geo.size.width, diffWidth(patch))
                            ScrollView([.vertical,.horizontal]) {
                                LazyVStack(alignment:.leading,spacing:0) {
                                    ForEach(patch.rows.indices,id:\.self) { i in
                                        DiffLine(row:patch.rows[i]).frame(width:width,alignment:.leading)
                                    }
                                }.frame(width:width,alignment:.leading).padding(.vertical,10).textSelection(.enabled)
                            }.id(version ?? records.first?.id)
                        }
                    } else {
                        Text("No net changes. Select a save to inspect it.").foregroundStyle(secondary).padding()
                        Spacer()
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                VStack(spacing:10) {
                    Image(systemName:"doc.text.magnifyingglass").font(.system(size:26)).foregroundStyle(green)
                    Text("No edits yet").font(.headline)
                    Text("Saved changes will appear here.").foregroundStyle(secondary)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }.onAppear { if let first = files.first { load(first.patch.path) } }
        .onChange(of:files.first?.id) { _ in
            if let selected, files.contains(where: { $0.patch.path == selected }) { load(selected) }
            else if let file = files.first { load(file.patch.path) }
            else { selected = nil; total = nil }
        }
    }
}

private struct DiffLine: View {
    let row: CodeRow
    var body: some View {
        let color = row.kind == .removed ? Theme.deletion : row.kind == .added ? green : Theme.text
        HStack(spacing:12) {
            Text(String(row.number)).frame(width:48,alignment:.trailing).foregroundStyle(secondary)
            Text(row.kind == .added ? "+" : row.kind == .removed ? "−" : " ")
            Text(verbatim:row.text.replacingOccurrences(of:"\t",with:"    ")).fixedSize()
            Spacer(minLength:16)
        }.font(.system(size:13,design:.monospaced)).foregroundStyle(color).frame(height:22)
         .background(color.opacity(row.kind == .context ? 0 : 0.07))
    }
}

private struct RunView: View {
    @ObservedObject var console: Console
    let folder: URL?
    @State private var follow = true
    var body: some View {
        VStack(spacing:12) {
            HStack(spacing:10) {
                Text("$").foregroundStyle(green).font(.headline)
                TextField("python test.py",text:$console.command)
                    .font(.system(size:14,design:.monospaced)).textFieldStyle(.plain)
                    .disabled(console.running).onSubmit { if let folder { console.start(in:folder) } }
                if console.running { Button("Stop",action:console.stop) }
                else {
                    Button("Run") { if let folder { console.start(in:folder) } }
                        .disabled(folder == nil || console.command.isEmpty).buttonStyle(.borderedProminent)
                        .foregroundStyle(ink)
                }
            }.padding(10).background(RoundedRectangle(cornerRadius:8).fill(surface))
            ScrollViewReader { proxy in
                ScrollView([.horizontal,.vertical]) {
                    VStack(alignment:.leading,spacing:0) {
                        Text(verbatim:console.output.isEmpty ? "Run a command here to stream its output." : console.output)
                            .font(.system(size:13,design:.monospaced)).lineSpacing(3)
                            .foregroundStyle(console.output.isEmpty ? secondary : Theme.text)
                            .fixedSize().textSelection(.enabled)
                        Color.clear.frame(width:1,height:1).id("tail")
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                 .onChange(of:console.output) { _ in if follow { proxy.scrollTo("tail",anchor:.bottomLeading) } }
            }
            Divider()
            HStack {
                Text(console.result).foregroundStyle(green)
                Text(console.directory).lineLimit(1).truncationMode(.head).foregroundStyle(secondary)
                Spacer()
                Toggle("Follow output",isOn:$follow).toggleStyle(.checkbox)
            }.font(.caption)
        }.padding(16)
    }
}
