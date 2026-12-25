import SwiftUI

private let mint = Theme.mint
private let muted = Theme.muted
private let divider = Theme.text.opacity(0.075)

private struct ToolStyle: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    @State private var hover = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Theme.text.opacity(configuration.isPressed ? 0.15 : hover && enabled ? 0.08 : 0)))
            .opacity(enabled ? 1 : 0.34)
            .onHover { hover = $0 }
    }
}

struct Panel: View {
    @ObservedObject var player: Player
    var body: some View {
        GeometryReader { frame in
            PanelLayout(player: player, activity:player.activity, narrow: frame.size.width < 244, mini: frame.size.width < 432 || frame.size.height < 260)
                .frame(width: frame.size.width, height: frame.size.height)
        }.ignoresSafeArea()
    }
}

private struct PanelLayout: View {
    @ObservedObject var player: Player
    @ObservedObject var activity: Activity
    let narrow: Bool
    let mini: Bool
    @State private var projects = false
    @State private var speeds = false
    @State private var choices: [HostApp] = []
    private var choosing: Bool { !choices.isEmpty }

    private func hostOption(_ target: HostApp?) -> some View {
        let selected = player.host?.id == target?.id
        return Button {
            choices = []
            player.attach(to: target)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: selected ? "checkmark" : "circle")
                    .font(.system(size: selected ? 10 : 6, weight: .semibold)).frame(width: 12)
                Text(target?.title ?? "Show in all apps").lineLimit(1)
                if target == .aiApps {
                    Text("3").font(.system(size: 9, weight: .medium))
                        .foregroundStyle(muted).padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Theme.text.opacity(0.07)))
                }
                Spacer(minLength: 0)
            }.font(.system(size: mini ? 11 : 13, weight: .medium))
                .foregroundStyle(selected ? mint : Theme.text)
                .padding(.horizontal, 10).frame(height: mini ? 24 : 30)
                .contentShape(Rectangle())
        }.buttonStyle(ToolStyle())
            .help(target == .aiApps ? "Codex · DeepSeek Harness · Antigravity" : target?.title ?? "Show in all apps")
    }

    private var hostList: some View {
        ScrollView {
            VStack(spacing: 0) {
                hostOption(nil)
                divider.frame(height: 1).padding(.horizontal, 8)
                ForEach(choices, id: \.id) { app in hostOption(app) }
            }.padding(5)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
         .background(Theme.canvas, ignoresSafeAreaEdges: [])
    }

    private func control(_ symbol: String, _ hint: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: mini ? 10 : 13, weight: .medium))
                .frame(width: mini ? 21 : 28, height: mini ? 22 : 28).contentShape(Rectangle())
        }.buttonStyle(ToolStyle()).help(hint).accessibilityLabel(hint)
    }

    private var titleBar: some View {
        let name = player.displayProject.map { ($0 as NSString).lastPathComponent } ?? "Keyflow"
        let unread = activity.unreadCounts.values.reduce(0,+)
        let state = player.reviewing != nil ? "Replay" : player.paused ? "Paused" : (player.showingDemo ? "Demo" : player.status.rawValue)
        let host = player.host?.title
        return HStack(spacing: mini ? 2 : 5) {
            Button {
                choices = []
                projects.toggle()
            } label: {
                HStack(spacing: mini ? 4 : 6) {
                    if !mini { Image(systemName: "folder").foregroundStyle(muted) }
                    Text(name).lineLimit(1).truncationMode(.middle)
                    if unread > 0 { badge(unread) }
                    else if !narrow { Image(systemName: "chevron.down").font(.system(size: 9)).foregroundStyle(muted) }
                }.padding(.horizontal, mini ? 1 : 6).frame(height: 24).contentShape(Rectangle())
            }.buttonStyle(ToolStyle()).help(unread > 0 ? "Open projects · \(unread) unread changes" : (player.automatic ? "Automatic · " + name : "Manual · " + name))
            Spacer(minLength: 0)
            HStack(spacing: 5) {
                Circle().fill(player.paused || player.status.warning ? Theme.warning : mint)
                    .frame(width: mini ? 5 : 6, height: mini ? 5 : 6)
                if !mini {
                    Text(state)
                    if player.waitingCount > 0 { Text("+\(player.waitingCount)").monospacedDigit() }
                }
            }.font(.system(size: 11, weight: .medium)).foregroundStyle(muted).fixedSize()
                .help(state).accessibilityElement(children: .ignore).accessibilityLabel(state)
            control(choosing ? "xmark" : "link", choosing ? "Close list" : (host.map { "Following " + $0 } ?? "Follow an app")) {
                projects = false
                choices = choosing ? [] : HostApp.running()
            }.foregroundStyle(host == nil && !choosing ? muted : mint)
            control(mini ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left",
                    mini ? "Expand" : "Mini mode") {
                player.window?.toggleSize(compact: mini)
            }
            control(player.pinned ? "pin.fill" : "pin", player.pinned ? "Unpin" : "Pin across desktops") {
                if player.host != nil { player.attach(to: nil) }
                player.pinned.toggle()
            }.foregroundStyle(player.pinned ? mint : muted)
        }.font(.system(size: mini ? 11 : 13, weight: .medium))
         .padding(.leading, mini ? 74 : 77).padding(.trailing, mini ? 6 : 11).frame(height: mini ? 31 : 39)
    }

    private func fileBar(_ patch: Patch) -> some View {
        HStack(spacing: mini ? 5 : 8) {
            if !mini { Image(systemName: "chevron.left.forwardslash.chevron.right").foregroundStyle(mint) }
            Text((patch.path as NSString).lastPathComponent)
                .font(.system(size: mini ? 10 : 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
            if !mini { Text((patch.path as NSString).deletingLastPathComponent)
                .foregroundStyle(muted).lineLimit(1).truncationMode(.head) }
            Spacer(minLength: 4)
            if patch.clipped { Text(mini ? "…" : "Truncated").foregroundStyle(muted) }
            Text("+\(patch.plus)").foregroundStyle(mint)
            Text("−\(patch.minus)").foregroundStyle(Theme.deletion)
        }.font(.system(size: mini ? 9 : 12, design: .monospaced))
         .padding(.horizontal, mini ? 9 : 16).frame(height: mini ? 19 : 34).help(patch.path)
    }

    private func rateLabel(_ rate:Double) -> String { rate == 0.5 ? "0.5×" : "\(Int(rate))×" }

    private var speedList: some View {
        VStack(spacing: 0) {
            ForEach([4.0, 2.0, 1.0, 0.5],id: \.self) { rate in
                Button {
                    player.speed = rate
                    UserDefaults.standard.set(rate, forKey:"rate")
                    speeds = false
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName:"checkmark").opacity(rate == player.speed ? 1 : 0)
                        Text(rateLabel(rate)).monospacedDigit()
                        Spacer(minLength:0)
                    }.padding(.horizontal,8).frame(width:mini ? 66 : 82,height:mini ? 22 : 27)
                     .foregroundStyle(rate == player.speed ? mint : Theme.text)
                     .contentShape(Rectangle())
                }.buttonStyle(ToolStyle()).accessibilityLabel(rateLabel(rate))
            }
        }.font(.system(size:mini ? 11 : 12,weight:.medium))
         .padding(4).background(RoundedRectangle(cornerRadius:9).fill(Theme.menu))
         .overlay(RoundedRectangle(cornerRadius:9).stroke(divider))
         .shadow(color:Theme.shadow.opacity(0.45),radius:10,y:3)
    }

    private func badge(_ count:Int) -> some View {
        Text(count > 99 ? "99+" : String(count))
            .font(.system(size:mini ? 9 : 11,weight:.bold)).monospacedDigit()
            .padding(.horizontal,5).frame(minWidth:mini ? 15 : 19,minHeight:mini ? 15 : 19)
            .foregroundStyle(Theme.canvas).background(Capsule().fill(mint)).fixedSize()
            .accessibilityLabel("\(count) unread changes")
    }

    private var projectList: some View {
        let counts = activity.unreadCounts
        let paths = Set(player.monitored.keys).union(counts.keys).sorted { a,b in
            if (counts[a] != nil) != (counts[b] != nil) { return counts[a] != nil }
            if (a == player.folder?.path) != (b == player.folder?.path) { return a == player.folder?.path }
            return a < b
        }
        return ScrollView {
            VStack(spacing:2) {
                ForEach(paths,id:\.self) { path in
                    let current = path == player.folder?.path
                    let count = counts[path] ?? 0
                    let available = activity.edits.contains { $0.project == path }
                    Button {
                        projects = false
                        player.review(path)
                    } label: {
                        HStack(spacing:7) {
                            Image(systemName:available ? "play.fill" : "folder")
                                .foregroundStyle(count > 0 || current ? mint : muted)
                            VStack(alignment:.leading,spacing:1) {
                                Text((path as NSString).lastPathComponent).fontWeight(.medium)
                                Text((path as NSString).deletingLastPathComponent)
                                    .font(.system(size:mini ? 9 : 10)).foregroundStyle(muted)
                            }.lineLimit(1).truncationMode(.head)
                            Spacer(minLength:3)
                            if count > 0 { badge(count) }
                            else if let status = player.monitored[path], status.warning {
                                Text(status.rawValue).foregroundStyle(Theme.warning)
                            } else if current { Text("Live").foregroundStyle(mint) }
                        }.frame(height:mini ? 31 : 40).padding(.horizontal,9).contentShape(Rectangle())
                    }.buttonStyle(ToolStyle()).disabled(!available)
                     .help(available ? (count > 0 ? "Replay \(count) unread changes · " : "Replay latest · ") + path : path)
                }
                divider.frame(height:1)
                Button {
                    player.setAutomatic(true)
                    projects = false
                } label: {
                    Label(player.automatic ? "Auto project ✓" : "Auto project", systemImage:"scope")
                        .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10)
                        .frame(height:mini ? 23 : 30).contentShape(Rectangle())
                }.buttonStyle(ToolStyle()).foregroundStyle(player.automatic ? mint : Theme.text)
                Button {
                    projects = false
                    player.choose()
                } label: {
                    Label(player.automatic ? "Choose folder…" : "Manual folder ✓",systemImage:"folder")
                        .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10)
                        .frame(height:mini ? 23 : 30).contentShape(Rectangle())
                }.buttonStyle(ToolStyle()).foregroundStyle(player.automatic ? Theme.text : mint)
            }.font(.system(size:mini ? 11 : 13)).padding(5)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Theme.canvas)
    }

    private var transport: some View {
        HStack(spacing: mini ? 1 : 4) {
            if player.patch != nil {
                control("arrow.counterclockwise", "Replay") {
                    if let p = player.patch { player.play(p) }
                }
                control(player.paused ? "play.fill" : "pause.fill", player.paused ? "Resume" : "Pause", player.toggle)
                if !narrow {
                    control("forward.end.fill", "Skip", player.skip)
                        .disabled(!player.showingDemo && !player.playing && player.queue.isEmpty)
                }
            }
            if player.reviewing != nil {
                Button("Back to live",action:player.returnToLive).buttonStyle(.plain)
                    .foregroundStyle(mint).padding(.horizontal,3)
            } else if player.showingDemo {
                Button("Exit demo", action: player.endDemo).buttonStyle(.plain).foregroundStyle(mint)
                    .padding(.horizontal, 4)
            } else {
                Button(action: player.demo) {
                    HStack(spacing: 5) {
                        if player.patch == nil { Image(systemName: "play.fill").font(.system(size: mini ? 8 : 10)) }
                        Text("Play demo")
                    }.padding(.horizontal, mini ? 4 : 7).frame(height: mini ? 22 : 28)
                }.buttonStyle(ToolStyle())
            }
            if player.folder != nil && player.patch == nil {
                control(player.paused ? "play.fill" : "pause.fill", player.paused ? "Resume" : "Pause", player.toggle)
            }
            Spacer(minLength: 1)
            control("list.bullet.rectangle", "Activity · Files, AI & Run") { player.openActivity?() }
                .foregroundStyle(muted)
            if !narrow && (mini || player.folder == nil) {
                control("folder", "Open folder", player.choose)
            }
            Button { speeds.toggle() } label: {
                HStack(spacing: 2) {
                    Text(rateLabel(player.speed)).monospacedDigit()
                    Image(systemName: "chevron.up").font(.system(size: 7, weight:.semibold))
                }.frame(width:mini ? 38 : 56,height:mini ? 19 : 26).foregroundStyle(mint)
                 .background(RoundedRectangle(cornerRadius: 5).fill(mint.opacity(0.12)))
            }.buttonStyle(ToolStyle()).help("Playback speed").accessibilityLabel("Playback speed " + rateLabel(player.speed))
            Color.clear.frame(width:mini ? 8 : 6)
        }.font(.system(size: mini ? 10 : 12, weight: .medium)).lineLimit(1)
         .padding(.horizontal, mini ? 6 : 11).frame(height: mini ? 28 : 44)
    }

    var body: some View {
        VStack(spacing: 0) {
            titleBar.zIndex(1)
            divider.frame(height: 1)
            if projects {
                projectList
            } else if choosing {
                hostList
            } else if let patch = player.patch {
                fileBar(patch)
                CodeView(patch: patch, id: player.revision, step: player.step, paused: player.paused, mini: mini)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.canvas)
                    .clipped()
            } else {
                WaitingView(comment: player.paused ? "Playback paused" : player.status.comment, mini: mini).clipped()
            }
            if !projects && !choosing && player.reviewing == nil {
                AgentBanner(feed:player.agents, mini:mini) {
                    player.agents.showAI = true
                    player.openActivity?()
                }
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    divider
                    if player.playing { mint.frame(width: proxy.size.width * player.progress) }
                }
            }.frame(height: 1)
            transport
        }.overlay(alignment:.bottomTrailing) {
            ResizeGrip().frame(width:16,height:16).help("Drag to resize")
        }.overlay(alignment:.bottomTrailing) {
            if speeds {
                ZStack(alignment:.bottomTrailing) {
                    Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture { speeds = false }
                    speedList.padding(.trailing, mini ? 10 : 14).padding(.bottom,mini ? 28 : 44)
                }
            }
        }.foregroundStyle(Theme.text)
         .background(Theme.chrome).ignoresSafeArea()
    }
}
