import AppKit
import SwiftUI

// Animate opacity on the compositor without redrawing the editor on every blink.
final class InsertionBar: NSView {
    var blinking = true {
        didSet { if oldValue != blinking { updateBlink() } }
    }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        updateColor()
        layer?.cornerRadius = 0.7
    }
    required init?(coder: NSCoder) { fatalError("Programmatic view only") }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateColor()
        updateBlink()
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColor()
    }
    private func updateColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = Theme.accent.cgColor
        }
    }
    private func updateBlink() {
        layer?.removeAnimation(forKey: "blink")
        guard window != nil, blinking, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let pulse = CAKeyframeAnimation(keyPath: "opacity")
        pulse.values = [1, 1, 0, 0, 1]
        pulse.keyTimes = [0, 0.46, 0.54, 0.92, 1]
        pulse.duration = 1.12
        pulse.repeatCount = .infinity
        layer?.add(pulse, forKey: "blink")
    }
}

private struct Caret: NSViewRepresentable {
    func makeNSView(context: Context) -> InsertionBar { InsertionBar(frame: .zero) }
    func updateNSView(_ nsView: InsertionBar, context: Context) {}
}

struct WaitingView: View {
    let comment: String
    let mini: Bool
    @State private var count = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let parts: [(String, NSColor)] = [
        ("import ", Theme.keyword), ("numpy ", Theme.function),
        ("as ", Theme.keyword), ("np", Theme.code)
    ]
    private var length: Int { parts.reduce(0) { $0 + $1.0.count } }
    private func code(_ n: Int) -> Text {
        var remaining = n
        return parts.reduce(Text("")) { line, part in
            let chunk = part.0.prefix(max(0,remaining))
            remaining -= part.0.count
            return line + Text(verbatim: String(chunk)).foregroundColor(Color(nsColor: part.1))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: mini ? 6 : 11) {
            // Reserve the full line so the first character stays anchored while typing.
            code(length).hidden().padding(.trailing, 6)
                .overlay(alignment: .leading) {
                    HStack(spacing: 3) {
                        code(count).fixedSize()
                        Caret().frame(width: mini ? 1.5 : 2.2, height: mini ? 15 : 23).accessibilityHidden(true)
                    }
                }
                .font(.system(size: mini ? 13 : 20, weight: .medium, design: .monospaced))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("import numpy as np")
            Text("# " + comment)
                .font(.system(size: mini ? 9.5 : 13, design: .monospaced).italic())
                .foregroundStyle(Color(nsColor: Theme.comment))
                .lineLimit(1).minimumScaleFactor(0.85)
        }
        .padding(.horizontal, mini ? 10 : 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RadialGradient(colors: [Theme.glow, Theme.canvas],
                                   center: .center, startRadius: 0, endRadius: 240), ignoresSafeAreaEdges: [])
        .task {
            if reduceMotion { count = length; return }
            while count < length && !Task.isCancelled {
                count += 1
                try? await Task.sleep(nanoseconds: 43_000_000)
            }
        }
    }
}
