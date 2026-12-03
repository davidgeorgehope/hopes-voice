import Foundation

/// English text to Kokoro phoneme tokens, with no espeak-ng (GPL) anywhere.
/// Pronunciations come from `cmu-lexicon.txt`, the CMU Pronouncing Dictionary (BSD-style license)
/// converted at build time to Kokoro's phoneme alphabet. A word that is not in the lexicon makes
/// the whole utterance unsupported, and the caller speaks it with the Apple voice instead.
nonisolated final class KokoroPhonemizer: @unchecked Sendable {
    private let lexicon: [String: String]

    init(lexicon: [String: String]) {
        self.lexicon = lexicon
    }

    convenience init(lexiconURL: URL) throws {
        let text = try String(contentsOf: lexiconURL, encoding: .utf8)
        var map = [String: String](minimumCapacity: 130_000)
        text.enumerateLines { line, _ in
            guard let space = line.firstIndex(of: " ") else { return }
            map[String(line[..<space])] = String(line[line.index(after: space)...])
        }
        self.init(lexicon: map)
    }

    /// Phoneme string for the text, or nil when any word cannot be pronounced from the lexicon.
    func phonemes(for text: String) -> String? {
        var out = ""
        var pendingSpace = false
        for piece in Self.pieces(of: text) {
            switch piece {
            case .punctuation(let mark):
                out += mark
                pendingSpace = true
            case .word(let word):
                guard let phones = pronunciation(of: word) else { return nil }
                if pendingSpace, !out.isEmpty { out += " " }
                out += phones
                pendingSpace = true
            }
        }
        return out.isEmpty ? nil : out
    }

    /// Token ids for the model (without the padding tokens the engine adds), or nil when unsupported.
    func tokens(for text: String) -> [Int64]? {
        guard let phones = phonemes(for: text) else { return nil }
        let ids = phones.unicodeScalars.compactMap { KokoroVocab.ids[$0.value] }
        return ids.isEmpty ? nil : ids
    }

    private func pronunciation(of word: String) -> String? {
        if let direct = lexicon[word] { return direct }
        if word.hasSuffix("'s"), let base = lexicon[String(word.dropLast(2))] {
            return base + Self.possessiveSuffix(after: base)
        }
        if word.hasSuffix("s"), word.count > 2, let base = lexicon[String(word.dropLast())] {
            return base + Self.possessiveSuffix(after: base)
        }
        return nil
    }

    /// z after voiced sounds, s after voiceless ones, iz after sibilants.
    static func possessiveSuffix(after phones: String) -> String {
        guard let last = phones.unicodeScalars.last.map({ Character($0) }) else { return "z" }
        if "szʃʒʧʤ".contains(last) { return "ᵻz" }
        if "ptkfθ".contains(last) { return "s" }
        return "z"
    }

    // MARK: Text splitting

    enum Piece: Equatable {
        case word(String)
        case punctuation(String)
    }

    private static let kept: Set<Character> = [".", ",", "!", "?", ";", ":"]

    static func pieces(of text: String) -> [Piece] {
        var pieces: [Piece] = []
        var current = ""
        func flush() {
            guard !current.isEmpty else { return }
            let isNumber = current.allSatisfy(\.isNumber)
            if isNumber, let value = Int(current) {
                for word in numberWords(value) { pieces.append(.word(word)) }
            } else {
                pieces.append(.word(current))
            }
            current = ""
        }
        for ch in text.lowercased().replacingOccurrences(of: "’", with: "'") {
            if ch.isLetter || ch == "'" || ch.isNumber {
                current.append(ch)
            } else if kept.contains(ch) {
                flush()
                pieces.append(.punctuation(String(ch)))
            } else {
                flush()
            }
        }
        flush()
        return pieces
    }

    // MARK: Numbers

    private static let ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                               "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen",
                               "eighteen", "nineteen"]
    private static let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    /// 0 to 999,999 as words ("21" is "twenty one"). Larger numbers are read digit by digit.
    static func numberWords(_ n: Int) -> [String] {
        if n < 20 { return [ones[n]] }
        if n < 100 { return [tens[n / 10]] + (n % 10 == 0 ? [] : [ones[n % 10]]) }
        if n < 1000 {
            return [ones[n / 100], "hundred"] + (n % 100 == 0 ? [] : numberWords(n % 100))
        }
        if n < 1_000_000 {
            return numberWords(n / 1000) + ["thousand"] + (n % 1000 == 0 ? [] : numberWords(n % 1000))
        }
        return String(n).compactMap { $0.wholeNumberValue }.map { ones[$0] }
    }
}
