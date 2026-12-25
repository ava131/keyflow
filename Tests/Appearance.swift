import SwiftUI
import AppKit

/// Render both appearances in the same offscreen windows without touching user preferences.
@main
struct AppearanceTest {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let player = Player()
        player.folder = URL(fileURLWithPath:"/demo/what-if")
        player.status = .watching
        player.host = .aiApps
        let panel = PlaybackPanel()
        let view = NSHostingView(rootView:Panel(player:player))
        view.sizingOptions = []
        panel.contentView = view
        panel.setContentSize(NSSize(width:264,height:176))
        let review = NSWindow(contentRect:NSRect(x:0,y:0,width:800,height:450),
                              styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        review.contentView = NSHostingView(rootView:ActivityView(player:player,activity:player.activity,feed:player.agents))
        let bar = InsertionBar(frame:NSRect(x:0,y:0,width:2,height:16))
        func render(_ view:NSView, _ file:String, _ light:Bool) throws {
            view.layoutSubtreeIfNeeded()
            let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:bitmap)
            try bitmap.representation(using:.png, properties:[:])!.write(to:URL(fileURLWithPath:".build/"+file+".png"))
            let sample = bitmap.colorAt(x:bitmap.pixelsWide-32,y:bitmap.pixelsHigh/2)!.usingColorSpace(.sRGB)!
            precondition(light ? sample.redComponent > 0.85 : sample.redComponent < 0.25, file)
        }
        for (name, light) in [("light",true), ("dark",false), ("day",true)] {
            let appearance = NSAppearance(named:light ? .aqua : .darkAqua)!
            panel.appearance = appearance
            review.appearance = appearance
            bar.appearance = appearance
            RunLoop.main.run(until:Date().addingTimeInterval(name == "light" ? 1.1 : 0.2))
            let caret = NSColor(cgColor:bar.layer!.backgroundColor!)!.usingColorSpace(.sRGB)!
            precondition(light ? caret.greenComponent < 0.6 : caret.greenComponent > 0.8)
            try render(view, name+"-idle", light)
            try render(review.contentView!,name+"-activity",light)
            player.patch = .demo
            player.step = Patch.demo.steps
            player.revision += 1
            RunLoop.main.run(until:Date().addingTimeInterval(0.15))
            try render(view, name+"-code",light)
            player.patch = nil
        }
        for _ in 0..<3 { player.activity.record(.demo,in:"/demo/transformer",unread:true) }
        player.activity.record(.demo,in:"/demo/gqa",unread:true)
        RunLoop.main.run(until:Date().addingTimeInterval(1.0))
        try render(view,"unread",true)
        player.review("/demo/transformer")
        player.toggle()
        RunLoop.main.run(until:Date().addingTimeInterval(0.1))
        try render(view,"review",true)
        player.returnToLive()
        print("PASS: light → dark → light, waiting, playback, insertion bar and Activity")
    }
}
