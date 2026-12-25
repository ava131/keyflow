import AppKit
import SwiftUI

extension NSColor {
    convenience init(_ hex:Int) {
        self.init(srgbRed: CGFloat(hex >> 16 & 255)/255, green: CGFloat(hex >> 8 & 255)/255, blue: CGFloat(hex & 255)/255, alpha:1)
    }
}

/// Keep colors dynamic until each window draws them. The SwiftUI controls and
/// AppKit editor use the same colors, including during a live appearance change.
enum Theme {
    private static func pair(_ light: Int, _ dark: Int) -> NSColor {
        let day = NSColor(light), night = NSColor(dark)
        return NSColor(name:nil) { appearance in
            appearance.bestMatch(from:[.aqua, .darkAqua]) == .darkAqua ? night : day
        }
    }

    static let canvas = Color(nsColor:pair(0xFCFDFE, 0x10141C))
    static let glow = Color(nsColor:pair(0xF5F9FC, 0x151C27))
    static let chrome = Color(nsColor:pair(0xEDF1F5, 0x171C25))
    static let menu = Color(nsColor:pair(0xFFFFFF, 0x242D39))
    static let banner = Color(nsColor:pair(0xE0F3EC, 0x192A30))
    static let shadow = Color(nsColor:pair(0xB6C3CE, 0x000000))
    static let text = Color(nsColor:pair(0x202C3B, 0xE4EAF0))
    static let muted = Color(nsColor:pair(0x536478, 0xA0AEC1))
    static let warning = Color(nsColor:pair(0x984900, 0xFFB454))
    static let accent = pair(0x006C54, 0x76E9BE)
    static let mint = Color(nsColor:accent)
    static let removed = pair(0xB12440, 0xFF999E)
    static let deletion = Color(nsColor:removed)

    static let code = pair(0x17283C, 0xDFE6F0)
    static let comment = pair(0x56677B, 0x8B9AB0)
    static let string = pair(0x326424, 0xB5DFAC)
    static let keyword = pair(0x7041AD, 0xC3A7FF)
    static let number = pair(0x944609, 0xFFC588)
    static let function = pair(0x155CA3, 0x95CCFF)
    static let typeName = pair(0x006963, 0x76E1CD)
    static let lineNumber = pair(0x607084, 0x8995A6)
    static let syntax = [comment, string, keyword, number, function, typeName]
}
