import AppKit

/// A passive companion to the user's foreground app, including in its full-screen Space.
final class PlaybackPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 560, height: 392),
                   styleMask: [.titled, .closable, .resizable, .miniaturizable,
                               .fullSizeContentView, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        title = "Keyflow"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        animationBehavior = .none
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        minSize = NSSize(width: 208, height: 138)
        applyPin(true)
    }

    private var regularFrame: NSRect?
    func toggleSize(compact: Bool) {
        let visible = (screen ?? NSScreen.main)?.visibleFrame ?? frame
        let target: NSRect
        if compact {
            target = regularFrame ?? NSRect(x: frame.maxX - 480, y: frame.maxY - 316, width: 480, height: 316)
        } else {
            regularFrame = frame
            target = NSRect(x: visible.maxX - 264 - 18, y: visible.maxY - 176 - 54, width: 264, height: 176)
        }
        var result = target
        result.origin.x = max(visible.minX, min(target.minX, visible.maxX - target.width))
        result.origin.y = max(visible.minY, min(target.minY, visible.maxY - target.height))
        setFrame(result, display: true, animate: false)
    }

    func conceal() {
        // Keep the panel transparent even if AppKit reorders it during a Space change.
        if alphaValue != 0 { alphaValue = 0 }
        if isVisible { orderOut(nil) }
    }

    func reveal() {
        if !isVisible { orderFrontRegardless() }
        if alphaValue != 1 { alphaValue = 1 }
    }

    func applyPin(_ pinned: Bool, following: Bool = false) {
        isFloatingPanel = pinned
        level = pinned ? .floating : .normal
        collectionBehavior = pinned
            ? [following ? .moveToActiveSpace : .canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary,
               .fullScreenDisallowsTiling, .transient]
            : [.managed, .fullScreenNone]
    }
}
