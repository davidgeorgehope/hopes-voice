import Foundation

/// A match from searching the whole board: a word, a folder, a saved phrase, or a word form.
struct SearchHit: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case word
        case folder
        case phrase
        case form
    }

    var id: String
    var kind: Kind
    var label: String
    /// Folder names from the root board down to the folder that holds this item. Empty means Home.
    var pathNames: [String]
    /// Folder ids to open, in order, to reach this item. Empty means it sits on Home.
    var pathIds: [String]
    var isHidden: Bool
    /// Word or folder id used to open or speak. For a form, this is the base button's slug.
    var targetId: String
    /// The spoken/added text; for a form this is "went", not "go".
    var spokenText: String
    var card: Card? = nil
    var imageURL: String? = nil

    var pathText: String {
        pathNames.isEmpty ? "Home" : "Home › " + pathNames.joined(separator: " › ")
    }
}

enum SearchGuideStep: Equatable, Sendable {
    case home
    case openFolder(id: String, name: String)
    case tapWord(slug: String, word: String)

    var highlightId: String {
        switch self {
        case .home: return "folderHome"
        case .openFolder(let id, _): return "folder:\(id)"
        case .tapWord(let slug, _): return slug
        }
    }

    var instruction: String {
        switch self {
        case .home: return "Tap Home"
        case .openFolder(_, let name): return "Tap \(name)"
        case .tapWord(_, let word): return "Tap \(word)"
        }
    }
}

struct SearchGuide: Equatable, Sendable {
    var targetLabel: String
    var steps: [SearchGuideStep]
    var index: Int = 0

    var next: SearchGuideStep? {
        steps.indices.contains(index) ? steps[index] : nil
    }

    var isFinished: Bool { index >= steps.count }
}

enum BoardFinder {
    static let recentCap = 20

    static func hits(
        query: String,
        cards: [Card],
        folders: [BoardFolder],
        phrases: [String],
        hidden: Set<String>,
        comingSoon: Set<String> = [],
        label: (String, String) -> String
    ) -> [SearchHit] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        var out: [SearchHit] = []

        for folder in folders {
            let name = label(folder.id, folder.name)
            if matches(name, folder.name, folder.id, query: needle) {
                let (names, ids) = path(to: folder.parentId, in: folders, label: label)
                out.append(
                    SearchHit(
                        id: "folder:\(folder.id)",
                        kind: .folder,
                        label: name,
                        pathNames: names,
                        pathIds: ids,
                        isHidden: hidden.contains("folder:\(folder.id)") || comingSoon.contains("folder:\(folder.id)"),
                        targetId: folder.id,
                        spokenText: name,
                        imageURL: folder.imageURL
                    )
                )
            }
        }

        for card in cards {
            let shown = label(card.slug, card.word)
            let parent = folders.first { $0.memberSlugs.contains(card.slug) }
            let (names, ids) = path(to: parent?.id, in: folders, label: label)
            let unavailable = hidden.contains(card.slug) || comingSoon.contains(card.slug)
            if matches(shown, card.word, card.slug, query: needle) {
                out.append(
                    SearchHit(
                        id: card.slug,
                        kind: .word,
                        label: shown,
                        pathNames: names,
                        pathIds: ids,
                        isHidden: unavailable,
                        targetId: card.slug,
                        spokenText: shown,
                        card: card,
                        imageURL: card.imageURL
                    )
                )
            } else {
                let forms = WordForms.forms(for: shown, as: WordClass.guess(for: shown.lowercased()))
                    .filter { $0.caseInsensitiveCompare(shown) != .orderedSame }
                if let form = forms.first(where: { $0.localizedCaseInsensitiveContains(needle) }) {
                    out.append(
                        SearchHit(
                            id: "form:\(card.slug):\(form)",
                            kind: .form,
                            label: form,
                            pathNames: names,
                            pathIds: ids,
                            isHidden: unavailable,
                            targetId: card.slug,
                            spokenText: form,
                            card: card,
                            imageURL: card.imageURL
                        )
                    )
                }
            }
        }

        for phrase in phrases where phrase.localizedCaseInsensitiveContains(needle) {
            out.append(
                SearchHit(
                    id: "phrase:\(phrase)",
                    kind: .phrase,
                    label: phrase,
                    pathNames: [],
                    pathIds: [],
                    isHidden: false,
                    targetId: phrase,
                    spokenText: phrase
                )
            )
        }

        return out.sorted { a, b in
            if a.isHidden != b.isHidden { return !a.isHidden }
            return a.label.localizedCaseInsensitiveCompare(b.label) == .orderedAscending
        }
    }

    /// Folder names and ids from the root down to `folderId` itself.
    static func path(
        to folderId: String?,
        in folders: [BoardFolder],
        label: (String, String) -> String
    ) -> (names: [String], ids: [String]) {
        guard let folderId else { return ([], []) }
        var names: [String] = []
        var ids: [String] = []
        var current: String? = folderId
        var seen = Set<String>()
        while let id = current, seen.insert(id).inserted, let folder = folders.first(where: { $0.id == id }) {
            names.insert(label(folder.id, folder.name), at: 0)
            ids.insert(folder.id, at: 0)
            current = folder.parentId
        }
        return (names, ids)
    }

    /// Steps from the open folder to the hit: Home if needed, each folder to open, then the word.
    static func guideSteps(to hit: SearchHit, currentPath: [String]) -> [SearchGuideStep] {
        var steps: [SearchGuideStep] = []
        let targetFolders = hit.pathIds
        let shared = currentPath.commonPrefix(with: targetFolders)
        let alreadyThere = shared.count == currentPath.count && shared.count == targetFolders.count
        if !alreadyThere && (currentPath != Array(shared) || currentPath.count > targetFolders.count) {
            if !currentPath.isEmpty { steps.append(.home) }
            for id in targetFolders {
                let name = zip(hit.pathIds, hit.pathNames).first { $0.0 == id }?.1 ?? id
                steps.append(.openFolder(id: id, name: name))
            }
        } else {
            for id in targetFolders.dropFirst(shared.count) {
                let name = zip(hit.pathIds, hit.pathNames).first { $0.0 == id }?.1 ?? id
                steps.append(.openFolder(id: id, name: name))
            }
        }
        switch hit.kind {
        case .word, .form:
            steps.append(.tapWord(slug: hit.targetId, word: hit.spokenText))
        case .folder:
            if steps.isEmpty || steps.last != .openFolder(id: hit.targetId, name: hit.label) {
                steps.append(.openFolder(id: hit.targetId, name: hit.label))
            }
        case .phrase:
            break
        }
        return steps
    }

    private static func matches(_ values: String..., query: String) -> Bool {
        values.contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

private extension Array where Element: Equatable {
    func commonPrefix(with other: [Element]) -> [Element] {
        var out: [Element] = []
        for (a, b) in zip(self, other) {
            guard a == b else { break }
            out.append(a)
        }
        return out
    }
}
