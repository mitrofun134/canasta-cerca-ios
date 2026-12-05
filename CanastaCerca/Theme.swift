import SwiftUI

/// Цвета сайта (public/style.css, :root) — те же, что в Android (res/values/colors.xml).
enum Theme {
    static let celeste = Color(hex: 0x0B5CAD)
    static let sol = Color(hex: 0xF6B40E)
    static let background = Color(hex: 0xF4F7FB)
    static let ink = Color(hex: 0x142235)
    static let muted = Color(hex: 0x5B6B80)
    static let line = Color(hex: 0xE2E8F0)
    static let bad = Color(hex: 0xC0392B)

    static let uiBackground = UIColor(hex: 0xF4F7FB)
    static let uiCeleste = UIColor(hex: 0x0B5CAD)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
