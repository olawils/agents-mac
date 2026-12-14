import SwiftUI
import SwiftTerm

/// One dark palette for the whole app. Neutrals + one accent (amber, used for "needs you").
enum Theme {
    static let canvas = NSColor(srgbRed: 0x17/255, green: 0x18/255, blue: 0x1B/255, alpha: 1)
    static let text = NSColor(srgbRed: 0xE6/255, green: 0xE8/255, blue: 0xEB/255, alpha: 1)
    static let accent = SwiftUI.Color(red: 0.89, green: 0.66, blue: 0.34)

    static func color(for status: AgentStatus) -> SwiftUI.Color {
        switch status {
        case .working: return SwiftUI.Color(red: 0.45, green: 0.66, blue: 0.86)
        case .waiting: return accent
        case .done: return SwiftUI.Color(red: 0.52, green: 0.74, blue: 0.56)
        case .stopped: return SwiftUI.Color(white: 0.48)
        }
    }

    static let minFont: CGFloat = 10, maxFont: CGFloat = 24, defaultFont: CGFloat = 13

    static func style(_ t: TerminalView, size: CGFloat) {
        t.font = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        t.nativeBackgroundColor = canvas
        t.nativeForegroundColor = text
        t.caretColor = NSColor(accent)
        t.optionAsMetaKey = false
        t.installColors(ansi)
    }

    private static func c(_ hex: UInt32) -> SwiftTerm.Color {
        let r = UInt16((hex >> 16) & 0xFF), g = UInt16((hex >> 8) & 0xFF), b = UInt16(hex & 0xFF)
        return SwiftTerm.Color(red: r * 257, green: g * 257, blue: b * 257)
    }

    private static let ansi: [SwiftTerm.Color] = [
        0x1F2125, 0xE06C6C, 0x8CC58A, 0xE3B35C, 0x6FA8DC, 0xC792D6, 0x6CC2C2, 0xC9CDD2,
        0x5C626B, 0xF08A8A, 0xA4D8A0, 0xF0C878, 0x8DBDEB, 0xD7A8E4, 0x8AD4D4, 0xECEEF0,
    ].map(c)
}
