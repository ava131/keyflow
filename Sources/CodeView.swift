import SwiftUI
import AppKit

struct CodeView: NSViewRepresentable {
    let patch: Patch
    let id: Int
    let step: Int
    let paused: Bool
    let mini: Bool
    func makeNSView(context: Context) -> CodeCanvas { CodeCanvas() }
    func updateNSView(_ view: CodeCanvas, context: Context) {
        if view.revision != id {
            view.revision = id
            view.patch = patch
            view.resetScroll()
            view.top = 0
        }
        view.mini = mini
        view.paused = paused
        view.step = step
        view.needsDisplay = true
    }
}

final class CodeCanvas: NSView {
    private let caret = InsertionBar(frame: .zero)
    var paused = false
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if caret.superview == nil { addSubview(caret) }
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
    var patch = Patch.demo
    var revision = -1
    var step = 0
    var top = 0
    private var x: CGFloat = 0
    private var maxOffset: CGFloat = 0
    private var verticalRemainder: CGFloat = 0
    func resetScroll() {
        x = 0
        verticalRemainder = 0
        previous = -1
        active = -1
    }
    var mini = false {
        didSet { if mini != oldValue { resetScroll() } }
    }
    private var font: NSFont { NSFont.monospacedSystemFont(ofSize:mini ? 10 : 14,weight:.regular) }
    private var small: NSFont { NSFont.monospacedSystemFont(ofSize:mini ? 8 : 11, weight:.regular) }
    private var height: CGFloat { mini ? 15 : 24 }
    private var active = -1
    private var previous = -1
    override var isFlipped: Bool { true }
    private var capacity: Int { max(1,Int((bounds.height - (mini ? 6 : 16))/height)) }
    private var lastTop: Int { max(0,patch.rows.count - capacity) }
    private static let tokens = try! NSRegularExpression(pattern: #"""
    (//.*|#.*)|("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`[^`]*`)|\b(const|var|let|return|if|else|for|do|while|try|catch|throw|true|false|null|nil|self|this|in|of|enum|struct|function|func|def|fn|class|interface|type|import|export|from|as|switch|case|break|continue|async|await|public|private|static|new|void|int|float|bool|boolean|string|number|val|fun|pass|and|or|not|None|True|False|with|yield|pub|use|guard|match)\b|\b([0-9]+(?:\.[0-9]+)?)\b|\b([A-Za-z_]\w*)(?=\s*\()|\b([A-Z]\w*)\b
    """#)

    private func highlighted(_ raw:String, removed:Bool) -> NSAttributedString {
        let s = raw.replacingOccurrences(of:"\t",with:"    ")
        let out = NSMutableAttributedString(string:s,attributes:[.font:font,.foregroundColor:removed ? Theme.removed : Theme.code])
        let whole = NSRange(location:0,length:out.length)
        if removed {
            out.addAttribute(.strikethroughStyle,value:1,range:whole)
        } else {
            for match in Self.tokens.matches(in:s,range:whole) {
                for i in 1..<match.numberOfRanges where match.range(at:i).location != NSNotFound {
                    out.addAttribute(.foregroundColor,value:Theme.syntax[i-1],range:match.range)
                }
            }
        }
        return out
    }

    override func scrollWheel(with event:NSEvent) {
        let unit = event.hasPreciseScrollingDeltas ? 1 : height
        verticalRemainder += event.scrollingDeltaY * unit
        let lines = Int(verticalRemainder / height)
        verticalRemainder -= CGFloat(lines) * height
        top = min(lastTop, max(0, top - lines))
        x = min(maxOffset, max(0, x - event.scrollingDeltaX * unit))
        needsDisplay = true
    }

    override func draw(_ dirtyRect:NSRect) {
        let rows = patch.rows
        guard !rows.isEmpty else { return }
        let current = rows.firstIndex { $0.end > step && $0.length > 0 } ?? rows.lastIndex { $0.length > 0 } ?? 0
        if current != active || step < previous || previous == -1 {
            if current >= top + capacity - 1 || current < top || step < previous {
                top = max(0,current - capacity * 2 / 3)
            }
            x = 0
            active = current
        }
        top = min(lastTop,top)
        let y0:CGFloat = mini ? 3 : 10
        let gutter:CGFloat = mini ? 33 : 65
        let visible = top..<min(rows.count,top+capacity)
        let strings = visible.map { index in
            highlighted(rows[index].shown(at:step),removed:rows[index].kind == .removed)
        }
        let widths = strings.map { $0.size().width }
        let available = max(1, bounds.width - gutter - (mini ? 9 : 27))
        maxOffset = max(0,(widths.max() ?? 0) - available)
        if step != previous && visible.contains(current) {
            x = step == patch.steps ? 0 : max(0, widths[current-top] - available)
        }
        x = min(maxOffset,x)
        var caretFrame: NSRect?
        for index in visible {
            let row = rows[index]
            let y = y0 + CGFloat(index-top)*height
            let focus = index == current && step < patch.steps
            if row.kind != .context {
                let tint = row.kind == .removed ? Theme.removed : Theme.accent
                tint.withAlphaComponent(focus ? 0.105 : 0.025).setFill()
                NSRect(x:0,y:y,width:bounds.width,height:height).fill()
                if focus {
                    tint.setFill()
                    NSRect(x:0,y:y,width:2,height:height).fill()
                }
                (row.kind == .removed ? "−" : "+").draw(at:NSPoint(x:mini ? 23 : 46,y:y+(mini ? 1 : 3)),withAttributes:[.font:font,.foregroundColor:tint])
            }
            let number = String(row.number) as NSString
            let attrs: [NSAttributedString.Key:Any] = [.font:small,.foregroundColor:focus ? Theme.accent : Theme.lineNumber]
            number.draw(at:NSPoint(x:(mini ? 20 : 37)-number.size(withAttributes:attrs).width,y:y+(mini ? 2 : 4)),withAttributes:attrs)
            let str = strings[index-top]
            let w = widths[index-top]
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect:NSRect(x:gutter-1,y:y,width:bounds.width-gutter+1,height:height)).addClip()
            str.draw(at:NSPoint(x:gutter-x,y:y+(mini ? 1 : 3)))
            let edge = gutter + 1 - x + w
            if index == current && row.kind == .added && edge >= gutter && edge + 2 <= bounds.width {
                caretFrame = NSRect(x:edge,y:y+(mini ? 1 : 3),width:mini ? 1.5 : 2,height:mini ? 12 : 18)
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        caret.isHidden = caretFrame == nil
        if let caretFrame { caret.frame = caretFrame }
        caret.blinking = caretFrame != nil && (paused || step == patch.steps)
        previous = step
        if lastTop > 0 {
            NSColor.labelColor.withAlphaComponent(0.18).setFill()
            let unit = bounds.height / CGFloat(rows.count)
            NSBezierPath(roundedRect:NSRect(x:bounds.width-5,y:CGFloat(top)*unit,width:3,height:max(8,unit*CGFloat(capacity))),xRadius:1.5,yRadius:1.5).fill()
        }
    }
}
