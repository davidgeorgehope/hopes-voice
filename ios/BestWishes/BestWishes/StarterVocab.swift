import Foundation

/// How full the starting board is. Just a preset of which buttons are shown;
/// a caregiver can tap "Show a few more words" to grow it, and revealed words stay.
enum StarterBoard: String, Codable, CaseIterable, Sendable {
    /// The first two rows of core words (12).
    case aFewWords
    /// All 36 core words, no folders.
    case coreWords
    /// All 36 core words and the family's folders (today's full core-word home).
    case coreAndFolders

    var title: String {
        switch self {
        case .aFewWords: return "A few words"
        case .coreWords: return "Core words"
        case .coreAndFolders: return "Core words and folders"
        }
    }

    var detail: String {
        switch self {
        case .aFewWords: return "The first two rows, about 12 core words."
        case .coreWords: return "All 36 core words, in their usual spots."
        case .coreAndFolders: return "The 36 core words, then the family's folders."
        }
    }
}

/// What to do with words the child is not ready for yet.
enum NotReadyStyle: String, Codable, CaseIterable, Sendable {
    /// Off the child's board; the seat is empty (as Hide works today).
    case hidden
    /// Dimmed on the child's board, and not tappable.
    case comingSoon

    var title: String {
        switch self {
        case .hidden: return "Empty spots"
        case .comingSoon: return "Coming soon (dimmed)"
        }
    }
}

/// Shown, coming soon (dimmed, no tap), or hidden (off the child's board).
enum ButtonVisibility: String, Codable, CaseIterable, Sendable {
    case shown
    case comingSoon
    case hidden

    var title: String {
        switch self {
        case .shown: return "On the board"
        case .comingSoon: return "Coming soon"
        case .hidden: return "Hidden"
        }
    }
}

/// Groups of core-word-home buttons a caregiver can reveal one at a time.
enum StarterVocab {
    /// First 12 core words (two rows of six).
    static let fewWordCount = 12
    /// Next 12, then the last 12, then folders.
    static let step = 12

    /// How many leading items on the core-word home a starter board should show.
    static func shownCount(for board: StarterBoard, total: Int) -> Int {
        switch board {
        case .aFewWords: return min(fewWordCount, total)
        case .coreWords: return min(CoreWords.words.count, total)
        case .coreAndFolders: return total
        }
    }

    /// Ends of each "show a few more" group: 12, 24, 36, then all (folders).
    static func groupEnds(total: Int) -> [Int] {
        var ends: [Int] = []
        var end = step
        while end < total {
            ends.append(end)
            end += step
        }
        if ends.last != total { ends.append(total) }
        return ends
    }

    /// The next group end after `currentShown`, or nil when everything is already shown.
    static func nextGroupEnd(currentShown: Int, total: Int) -> Int? {
        groupEnds(total: total).first { $0 > currentShown }
    }

    static func board(forShownCount count: Int, total: Int) -> StarterBoard {
        if count <= fewWordCount && count < CoreWords.words.count { return .aFewWords }
        if count <= CoreWords.words.count && count < total { return .coreWords }
        return .coreAndFolders
    }
}
