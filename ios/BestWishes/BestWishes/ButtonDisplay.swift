import SwiftUI
import UIKit

/// What a board button shows: picture, word, or both.
enum ButtonContentMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case pictureAndWord
    case pictureOnly
    case wordOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pictureAndWord: return "Picture and word"
        case .pictureOnly: return "Picture only"
        case .wordOnly: return "Word only"
        }
    }

    var showsPicture: Bool { self != .wordOnly }
    var showsWord: Bool { self != .pictureOnly }
}

/// How large the word is on buttons and on the message bar.
enum ButtonTextSize: String, Codable, CaseIterable, Identifiable, Sendable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    var scale: CGFloat {
        switch self {
        case .small: return 0.85
        case .medium: return 1.0
        case .large: return 1.28
        }
    }
}

/// Typeface for button and message-bar words. Plain is the system font, easier for some readers.
enum ButtonFontChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case rounded
    case plain

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rounded: return "Rounded"
        case .plain: return "Plain (easier to read)"
        }
    }

    var design: Font.Design {
        switch self {
        case .rounded: return .rounded
        case .plain: return .default
        }
    }
}

/// Resolved look for buttons and the message bar. Defaults match today's picture-and-word cards.
struct ButtonDisplay: Equatable, Sendable {
    var content: ButtonContentMode
    var wordAbovePicture: Bool
    var textSize: ButtonTextSize
    var font: ButtonFontChoice

    static let `default` = ButtonDisplay(
        content: .pictureAndWord,
        wordAbovePicture: false,
        textSize: .medium,
        font: .rounded
    )

    func resolved(_ override: ButtonContentMode?) -> ButtonContentMode {
        override ?? content
    }

    func showsPicture(_ override: ButtonContentMode? = nil) -> Bool {
        resolved(override).showsPicture
    }

    func showsWord(_ override: ButtonContentMode? = nil) -> Bool {
        resolved(override).showsWord
    }

    func labelFont(size: CGFloat, weight: Font.Weight = .heavy) -> Font {
        .system(size: (size * textSize.scale).rounded(), weight: weight, design: font.design)
    }

    func with(content: ButtonContentMode) -> ButtonDisplay {
        var copy = self
        copy.content = content
        return copy
    }
}

private enum ButtonDisplayKey: EnvironmentKey {
    static let defaultValue = ButtonDisplay.default
}

extension EnvironmentValues {
    var buttonDisplay: ButtonDisplay {
        get { self[ButtonDisplayKey.self] }
        set { self[ButtonDisplayKey.self] = newValue }
    }
}

/// A compact sample card used in Settings as the picture-style picker and live preview.
struct ButtonDisplaySample: View {
    var word: String
    var display: ButtonDisplay
    var selected: Bool = false
    var identifier: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            if display.wordAbovePicture, display.showsWord() { sampleLabel }
            if display.showsPicture() {
                Image(systemName: "figure.walk")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
            }
            if !display.wordAbovePicture, display.showsWord() { sampleLabel }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 96)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(selected ? Theme.coral : Theme.cardStroke, lineWidth: selected ? 4 : 2)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(identifier ?? "buttonDisplaySample-\(display.content.rawValue)")
        .accessibilityLabel(display.content.title)
        .accessibilityValue(word)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var sampleLabel: some View {
        Text(word)
            .font(display.labelFont(size: 15))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
    }
}


/// A single numeral or letter that should be drawn huge, filling the tile,
/// with no picture and no separate caption band.
enum GlyphTile {
    static func isSingleLetter(_ label: String) -> Bool {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 1, let character = trimmed.first else { return false }
        return character.isLetter
    }

    static func isAlphabetBoardTitle(_ title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return ["ABCs", "ABC", "Alphabet", "Letters", "Letter"].contains {
            $0.caseInsensitiveCompare(trimmed) == .orderedSame
        }
    }

    /// Numerals are always glyph tiles. A single letter is, on an alphabet board.
    static func fillsTile(_ label: String, boardTitle: String?) -> Bool {
        if NumberButtons.isNumeral(label) { return true }
        guard isSingleLetter(label), let boardTitle, isAlphabetBoardTitle(boardTitle) else {
            return false
        }
        return true
    }

    /// A font size that fills most of the tile, leaving a small inset so the glyph
    /// does not touch the border. Two-digit numerals shrink to fit.
    static func fontSize(fitting text: String, in size: CGSize) -> CGFloat {
        let inset = min(size.width, size.height) * 0.10
        let maxWidth = max(size.width - inset * 2, 1)
        let maxHeight = max(size.height - inset * 2, 1)
        var low: CGFloat = 8
        var high = max(maxWidth, maxHeight)
        var best = low
        for _ in 0..<18 {
            let mid = (low + high) / 2
            let font = UIFont.systemFont(ofSize: mid, weight: .heavy)
            let used = (text as NSString).boundingRect(
                with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font],
                context: nil
            ).integral.size
            if used.width <= maxWidth && used.height <= maxHeight {
                best = mid
                low = mid
            } else {
                high = mid
            }
        }
        return best.rounded(.down)
    }
}
