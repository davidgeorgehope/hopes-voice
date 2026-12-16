import SwiftUI
import UIKit

enum Theme {
    /// Warm table-top, not a consumer AAC clone.
    static let board = Color(red: 0.91, green: 0.86, blue: 0.76)
    static let ink = Color(red: 0.11, green: 0.10, blue: 0.09)
    static let cardFill = Color(red: 1.00, green: 0.99, blue: 0.97)
    static let cardStroke = Color(red: 0.11, green: 0.10, blue: 0.09)
    static let labelWell = Color(red: 0.11, green: 0.10, blue: 0.09)
    static let cream = Color(red: 0.98, green: 0.95, blue: 0.90)
    static let coral = Color(red: 0.89, green: 0.35, blue: 0.27)
    static let slate = Color(red: 0.12, green: 0.16, blue: 0.22)
    static let muted = Color(red: 0.42, green: 0.38, blue: 0.33)

    /// Sheet card on a dark board (#201): near-black, a little lighter than the default black board.
    static let sheetDark = Color(red: 0.118, green: 0.118, blue: 0.118)

    /// True when the board background is dark, the same cut contrastingInk uses for light text.
    static func boardIsDark(_ hex: String) -> Bool {
        var raw = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if raw.hasPrefix("#") { raw.removeFirst() }
        guard raw.count == 6, let value = Int(raw, radix: 16) else { return false }
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        return 0.2126 * r + 0.7152 * g + 0.0722 * b < 0.45
    }

    /// Readable ink on a board background: cream on dark canvases, dark ink on cream.
    static func contrastingInk(forBackgroundHex hex: String) -> Color {
        var raw = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if raw.hasPrefix("#") { raw.removeFirst() }
        guard raw.count == 6, let value = Int(raw, radix: 16) else { return ink }
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return luminance < 0.45 ? cream : ink
    }
}


extension View {
    /// Settings and Help use the system sheet colors, which are white in Light Mode even over the default black board
    /// (#201). On a dark board they use the dark appearance instead; on a light board nothing changes.
    @ViewBuilder
    func sheetFollowsBoard(_ backgroundHex: String) -> some View {
        if Theme.boardIsDark(backgroundHex) {
            environment(\.colorScheme, .dark)
        } else {
            self
        }
    }
}

extension Color {
    init?(hex: String) {
        var raw = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if raw.hasPrefix("#") { raw.removeFirst() }
        guard raw.count == 6, let value = UInt32(raw, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }

    var hexString: String {
        let resolved = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard resolved.getRed(&r, green: &g, blue: &b, alpha: &a) else { return "000000" }
        return String(format: "%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
}
