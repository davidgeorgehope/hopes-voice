import Foundation

/// Saved sentences a child can say with one tap. Kept per profile, newest first.
struct QuickPhrases: Codable, Equatable, Sendable {
    var phrases: [String]

    /// What a new profile starts with: short, everyday, easy to change.
    static let starters = QuickPhrases(phrases: [
        "I need help",
        "I want more",
        "I'm all done",
        "Yes",
        "No",
        "Thank you",
        "I need a break",
        "I don't like that",
    ])

    /// Adds a phrase at the top. Blank text and repeats (any case) are ignored.
    @discardableResult
    mutating func add(_ text: String) -> Bool {
        let phrase = Self.clean(text)
        guard !phrase.isEmpty,
              !phrases.contains(where: { $0.caseInsensitiveCompare(phrase) == .orderedSame }) else { return false }
        phrases.insert(phrase, at: 0)
        return true
    }

    mutating func remove(_ phrase: String) {
        phrases.removeAll { $0 == phrase }
    }

    /// Buttons whose pictures show a phrase, in word order: "I want more" → I, want, more.
    /// Two-word buttons ("thank you") win over single words; "I'm" uses I and "don't" uses not.
    static func pictureCards(for phrase: String, lookup: (String) -> Card?) -> [Card] {
        var words: [String] = []
        for raw in phrase.lowercased().split(whereSeparator: { $0.isWhitespace }) {
            let token = String(raw).replacingOccurrences(of: "’", with: "'")
                .trimmingCharacters(in: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted)
            guard !token.isEmpty else { continue }
            if token.hasSuffix("n't") {
                // don't → not, can't → can not, isn't → is not.
                let stem = String(token.dropLast(3))
                switch stem {
                case "ca": words.append("can")
                case "do", "does", "did", "wo", "": break
                default: words.append(stem)
                }
                words.append("not")
            } else if let apostrophe = token.firstIndex(of: "'") {
                words.append(String(token[..<apostrophe]))
            } else {
                words.append(token)
            }
        }
        var cards: [Card] = []
        var index = 0
        while index < words.count {
            if index + 1 < words.count, let pair = lookup(words[index] + " " + words[index + 1]) {
                cards.append(pair)
                index += 2
            } else {
                if let card = lookup(words[index]), !cards.contains(where: { $0.slug == card.slug }) {
                    cards.append(card)
                }
                index += 1
            }
        }
        return cards
    }

    /// One space between words, no space at the ends.
    static func clean(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
