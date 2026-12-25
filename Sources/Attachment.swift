import AppKit

struct HostApp: Equatable {
    let id: String
    let title: String
    static let codex = HostApp(id: "com.openai.codex", title: "Codex")

    static let deepSeek = HostApp(id: "com.deepseek.dsh", title: "DeepSeek Harness")
    static let antigravity = HostApp(id: "com.google.antigravity", title: "Antigravity")
    static let aiApps = HostApp(id: "group:ai-apps", title: "AI apps")
    static let clients: [HostApp] = [.codex, .deepSeek, .antigravity]

    func includes(_ bundleID: String?) -> Bool {
        if self == .aiApps { return Self.clients.contains { $0.id == bundleID } }
        return id == bundleID
    }

    static func running() -> [HostApp] {
        var apps: [HostApp] = [.aiApps] + clients
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier,
                  !apps.contains(where: { $0.id == id }), let name = app.localizedName else { continue }
            apps.append(HostApp(id: id, title: name))
        }
        return apps
    }
}

extension Player {
    func attach(to host: HostApp?) {
        self.host = host
        if host != nil { pinned = true }
        UserDefaults.standard.set(host?.id, forKey: "hostID")
        UserDefaults.standard.set(host?.title, forKey: "hostTitle")
        follower.reset()
        updateVisibility()
    }

    func updateVisibility() { visibility.refresh(self) }
}
