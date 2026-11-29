import SwiftUI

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
