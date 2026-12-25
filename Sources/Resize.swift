import SwiftUI
import AppKit

/// Use screen coordinates so moving the left or bottom edge does not
/// change the origin of the drag while it is in progress.
struct ResizeGrip: NSViewRepresentable {
    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ nsView: Grip, context: Context) {}
    final class Grip: NSView {
        private var origin = NSPoint.zero
        private var initial = NSRect.zero
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor:.crosshair) }
        override func mouseDown(with event:NSEvent) {
            origin = NSEvent.mouseLocation
            initial = window?.frame ?? .zero
        }
        override func mouseDragged(with event:NSEvent) {
            guard let w = window else { return }
            let point = NSEvent.mouseLocation
            let width = max(w.minSize.width, initial.width + point.x - origin.x)
            let height = max(w.minSize.height, initial.height + origin.y - point.y)
            w.setFrame(NSRect(x:initial.minX,y:initial.maxY-height,width:width,height:height),display:true)
        }
        override func draw(_ dirtyRect:NSRect) {
            Theme.lineNumber.setStroke()
            for n in [5,9] {
                let line = NSBezierPath()
                line.move(to:NSPoint(x:bounds.maxX-4-CGFloat(n),y:4))
                line.line(to:NSPoint(x:bounds.maxX-4,y:4+CGFloat(n)))
                line.stroke()
            }
        }
    }
}
