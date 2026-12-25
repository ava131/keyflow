import SwiftUI

private let accent = Theme.mint
private let subtle = Theme.muted

struct AgentView: View {
    @ObservedObject var feed: AgentFeed
    @State private var selection: String?

    var body: some View {
        VStack(spacing:0) {
            HStack {
                Toggle("Watch AI commands",isOn:Binding(get:{feed.enabled},set:feed.setEnabled))
                    .toggleStyle(.switch).controlSize(.small)
                Spacer()
                if !feed.active.isEmpty {
                    Text("Active · " + feed.active.joined(separator:"   ")).lineLimit(1).foregroundStyle(accent)
                } else if AgentLog.node == nil {
                    Text("DeepSeek requires Node 24").foregroundStyle(Theme.warning)
                } else {
                    Text("Current project · local sessions").foregroundStyle(subtle)
                }
                Button("Clear",action:feed.clear).disabled(feed.events.isEmpty)
            }.padding(.horizontal,16).frame(height:42)
            Divider()
            HStack(spacing:0) {
                ScrollView {
                    LazyVStack(spacing:4) {
                        ForEach(feed.events) { item in
                            Button { selection = item.id } label: {
                                VStack(alignment:.leading,spacing:6) {
                                    HStack {
                                        Text(item.source).fontWeight(.medium)
                                        Spacer()
                                        Text(item.date,style:.time).foregroundStyle(subtle)
                                    }.font(.system(size:11))
                                    Text(verbatim:item.command).font(.system(size:12,design:.monospaced))
                                        .lineLimit(2).multilineTextAlignment(.leading)
                                    Text(item.status).font(.caption).foregroundStyle(statusColor(item))
                                }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
                                 .background(RoundedRectangle(cornerRadius:7).fill(item.id == chosen?.id ? accent.opacity(0.12) : .clear))
                                 .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }.padding(7)
                }.frame(width:235)
                Divider()
                if let item = chosen {
                    VStack(alignment:.leading,spacing:10) {
                        HStack {
                            Text(item.source).fontWeight(.semibold)
                            Text(item.status).foregroundStyle(statusColor(item))
                            Spacer()
                            Button("Follow latest") { selection = nil }.disabled(selection == nil)
                        }
                        Divider()
                        ScrollView {
                            VStack(alignment:.leading,spacing:12) {
                                Text(verbatim:"$ " + item.command).foregroundStyle(accent)
                                Text(verbatim:item.output.isEmpty ? (item.running ? "Waiting for tool output…" : "No text output recorded.") : item.output)
                            }.font(.system(size:12.5,design:.monospaced))
                             .lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                             .frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled)
                        }.id(item.id).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                    }.padding(15)
                } else {
                    VStack(spacing:10) {
                        Image(systemName:"terminal").font(.system(size:26)).foregroundStyle(accent)
                        Text(feed.enabled ? "Waiting for AI commands" : "AI monitoring is off").font(.headline)
                        Text("New shell calls from Codex, DeepSeek Harness and Antigravity appear here when logged.")
                            .foregroundStyle(subtle).multilineTextAlignment(.center).frame(maxWidth:340)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            }
            Divider()
            Text("Output appears when the agent records it. It may be delayed or trimmed and can contain sensitive text.")
                .font(.caption).foregroundStyle(subtle).padding(10)
        }.onChange(of:feed.events.first?.id) { _ in
            if !feed.events.contains(where:{ $0.id == selection }) { selection = nil }
        }
    }
    private var chosen: AgentCommand? { feed.events.first { $0.id == selection } ?? feed.events.first }
}

private func statusColor(_ item:AgentCommand) -> Color {
    if item.running { return Theme.warning }
    return ["Done","Exit 0"].contains(item.status) ? accent : Theme.deletion
}

struct AgentBanner: View {
    @ObservedObject var feed: AgentFeed
    let mini:Bool
    let open: () -> Void
    var body: some View {
        if feed.preview != nil || !feed.active.isEmpty {
            Button(action:open) {
                HStack(spacing:6) {
                    Image(systemName:"terminal").foregroundStyle(accent)
                    if let item = feed.preview {
                        Text(item.status).foregroundStyle(statusColor(item)).fixedSize()
                        VStack(alignment:.leading, spacing:2) {
                            Text(verbatim:String(item.command.split(separator:"\n").first ?? ""))
                            if let line = item.output.split(separator:"\n").last {
                                Text(verbatim:String(line)).foregroundStyle(subtle)
                            }
                        }
                    } else {
                        Text("Active · " + feed.active.joined(separator:" · "))
                    }
                    Spacer(minLength:0)
                    Image(systemName:"chevron.right").foregroundStyle(subtle)
                }.font(.system(size:mini ? 10 : 12,design:.monospaced)).lineLimit(1)
                 .padding(.horizontal,10).padding(.vertical,mini ? 5 : 7)
                 .background(Theme.banner)
            }.buttonStyle(.plain).help("Open AI commands and output")
        }
    }
}
