import Foundation

/// What to say, if anything, while a person is typing on the keyboard page.
enum TypingSpeak {
    struct Settings: Equatable, Sendable {
        var letters: Bool
        var words: Bool
        var sentences: Bool
        var punctuation: Bool
        var bigKeys: Bool

        static let `default` = Settings(
            letters: false,
            words: false,
            sentences: true,
            punctuation: false,
            bigKeys: true
        )
    }

    static let sentenceEnders: Set<Character> = [".", "!", "?"]

    /// Spoken name for a punctuation key, in plain language.
    static func punctuationName(_ addition: String) -> String? {
        switch addition {
        case ".": return "period"
        case ",": return "comma"
        case "?": return "question mark"
        case "!": return "exclamation mark"
        case "'", "’": return "apostrophe"
        case "-": return "hyphen"
        case ";": return "semicolon"
        case ":": return "colon"
        default: return nil
        }
    }

    /// Cues to speak after `addition` is appended to `before`. Empty if nothing should be said.
    static func utterances(before: String, addition: String, settings: Settings) -> [String] {
        guard !addition.isEmpty else { return [] }
        var out: [String] = []
        if settings.letters, addition.count == 1, let ch = addition.first, ch.isLetter || ch.isNumber {
            out.append(String(ch).lowercased())
        }
        if settings.punctuation, let name = punctuationName(addition) {
            out.append(name)
        }
        let sentence = settings.sentences ? sentenceJustCompleted(before: before, addition: addition) : nil
        if settings.words, sentence == nil, let word = wordJustCompleted(before: before, addition: addition) {
            out.append(word)
        }
        if let sentence {
            out.append(sentence)
        }
        return out
    }

    /// Single string to hand to the voice, or nil when silent.
    static func speech(before: String, addition: String, settings: Settings) -> String? {
        let parts = utterances(before: before, addition: addition, settings: settings)
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: ". ")
    }

    static func wordJustCompleted(before: String, addition: String) -> String? {
        guard completesWord(addition) else { return nil }
        let trimmed = before.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw = trimmed.split(whereSeparator: { $0.isWhitespace }).last else { return nil }
        let keep = CharacterSet(charactersIn: "'’")
        let word = String(raw).trimmingCharacters(in: CharacterSet.punctuationCharacters.subtracting(keep))
        return word.isEmpty ? nil : word
    }

    static func sentenceJustCompleted(before: String, addition: String) -> String? {
        guard addition.count == 1, let ch = addition.first, sentenceEnders.contains(ch) else { return nil }
        var start = before.startIndex
        if let last = before.lastIndex(where: { sentenceEnders.contains($0) }) {
            start = before.index(after: last)
        }
        let body = String(before[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        return body + addition
    }

    private static func completesWord(_ addition: String) -> Bool {
        if addition.first?.isWhitespace == true { return true }
        if addition.count == 1, let ch = addition.first, ch.isPunctuation || ch.isSymbol, ch != "'", ch != "’" {
            return true
        }
        return false
    }
}
