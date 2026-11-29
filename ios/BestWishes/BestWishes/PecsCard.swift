import SwiftUI

/// Classic PECS card: white (or a light wash of the word-class color), dark word,
/// thin colored border. Used by board buttons, the core row, and message-bar chips.
enum PecsCard {
    /// Near-white fills (the default cream, or "other") get a plain white card and an ink rim.
    static func isPlainFill(_ hex: String?) -> Bool {
        guard let hex else { return true }
        let h = hex.trimmingCharacters(in: .whitespaces).uppercased()
        return h.isEmpty || h == "FFFFFF" || h == "FFF" || h == "FCFCF7" || h == CellStyle.default.backgroundHex
    }

    /// A very light tint of the word-class color, or plain white.
    static func paper(_ color: Color?, hex: String? = nil) -> Color {
        if let hex, isPlainFill(hex) { return .white }
        guard let color else { return .white }
        return color.mix(with: .white, by: 0.88)
    }

    /// Word-class color for the rim. Falls back to ink when the cell has no class color.
    static func rim(fill: Color?, fillHex: String?, border: Color?, highlighted: Bool) -> Color {
        if highlighted { return Theme.coral }
        if let fillHex, !isPlainFill(fillHex), let fill { return fill }
        return border ?? Theme.cardStroke
    }
}

private enum PictureUnderLabelKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Settings › "Picture under the label": the word sits at the top of the card.
    var pictureUnderLabel: Bool {
        get { self[PictureUnderLabelKey.self] }
        set { self[PictureUnderLabelKey.self] = newValue }
    }
}


/// The word on a PECS card: dark text on the paper, no heavy bar.
struct PecsCardLabel: View {
    let text: String
    var size: CGFloat
    var compact: Bool
    var design: Font.Design = .rounded

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .heavy, design: design))
            .foregroundStyle(Theme.ink)
            .lineLimit(text.contains(" ") ? 2 : 1)
            .minimumScaleFactor(0.5)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 5)
            .padding(.vertical, compact ? 3 : 5)
            .fixedSize(horizontal: false, vertical: true)
    }
}
