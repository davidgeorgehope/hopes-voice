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


/// How a PECS word or folder title is laid out on a button.
enum PecsCardLabelLayout {
    /// Hyphens (and slashes) become valid wrap points so "trick-or-treat" can split
    /// cleanly instead of truncating mid-word to "trick-or-t…".
    static func wrappableText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "-", with: "-\u{200B}")
            .replacingOccurrences(of: "/", with: "/\u{200B}")
    }

    /// One or two lines, never more. Two-word titles ("Social Skills") and hyphenated
    /// labels both get two lines; a short single word still sits on one line.
    static var lineLimit: Int { 2 }

    /// Shrink to fit before ellipsizing. Still large enough to stay readable.
    static var minimumScale: CGFloat { 0.45 }
}

/// The word on a PECS card: dark text on the paper, no heavy bar.
struct PecsCardLabel: View {
    let text: String
    var size: CGFloat
    var compact: Bool
    var design: Font.Design = .rounded
    /// True when the caller gives the label an exact frame: the text then scales down to fit
    /// that frame instead of growing taller than it and being cropped.
    var fitsFrame: Bool = false

    var body: some View {
        let titleText = Text(PecsCardLabelLayout.wrappableText(text))
            .font(.system(size: size, weight: .heavy, design: design))
            .foregroundStyle(Theme.ink)
            .lineLimit(PecsCardLabelLayout.lineLimit)
            .minimumScaleFactor(PecsCardLabelLayout.minimumScale)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 5)
            .padding(.vertical, compact ? 3 : 5)
        if fitsFrame {
            titleText
        } else {
            titleText.fixedSize(horizontal: false, vertical: true)
        }
    }
}
