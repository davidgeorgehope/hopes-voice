import Foundation

extension CardStore {
    var searchHits: [SearchHit] {
        BoardFinder.hits(
            query: searchQuery,
            cards: cards,
            folders: grouping.folders,
            phrases: quickPhrases.phrases,
            hidden: hiddenSlugs,
            comingSoon: comingSoonSlugs,
            label: { id, fallback in
                let overlay = labelOverlays[id]?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let overlay, !overlay.isEmpty { return overlay }
                return fallback
            }
        )
    }

    var isGuidingSearch: Bool { searchGuide != nil && searchGuide?.isFinished == false }

    func recordRecentSearch(_ raw: String? = nil) {
        let query = (raw ?? searchQuery).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        var next = recentSearches.filter { $0.caseInsensitiveCompare(query) != .orderedSame }
        next.insert(query, at: 0)
        if next.count > BoardFinder.recentCap { next = Array(next.prefix(BoardFinder.recentCap)) }
        recentSearches = next
        cache.saveRecentSearches(next, for: activeProfile)
    }

    func clearRecentSearches() {
        recentSearches = []
        cache.saveRecentSearches([], for: activeProfile)
    }

    func showHiddenSearchHit(_ hit: SearchHit) {
        setVisibility(.shown, of: hit.kind == .folder ? "folder:\(hit.targetId)" : hit.targetId)
    }

    func startGuide(for hit: SearchHit) {
        recordRecentSearch(hit.kind == .form ? hit.spokenText : hit.label)
        if hit.kind == .phrase {
            addPhraseToMessageBar(hit.spokenText)
            searchGuide = nil
            setSearchQuery("")
            return
        }
        if hit.isHidden {
            showHiddenSearchHit(hit)
        }
        let steps = BoardFinder.guideSteps(to: hit, currentPath: folderPath)
        guard !steps.isEmpty else {
            searchGuide = nil
            setSearchQuery("")
            return
        }
        searchGuide = SearchGuide(targetLabel: hit.spokenText, steps: steps)
        setSearchQuery("")
    }

    func cancelGuide() {
        searchGuide = nil
    }

    func highlightIdForGuide() -> String? {
        searchGuide?.next?.highlightId
    }

    func isGuideHighlighted(_ id: String) -> Bool {
        highlightIdForGuide() == id
    }

    func isGuideDimmed(_ id: String) -> Bool {
        guard isGuidingSearch else { return false }
        return highlightIdForGuide() != id
    }

    /// Perform the current guide step if `id` is the highlighted control, and advance.
    @discardableResult
    func advanceGuide(ifMatching id: String) -> Bool {
        guard let next = searchGuide?.next, next.highlightId == id else { return false }
        performGuideStep(next)
        searchGuide?.index += 1
        if searchGuide?.isFinished == true { searchGuide = nil }
        return true
    }

    private func performGuideStep(_ step: SearchGuideStep) {
        switch step {
        case .home:
            goHome()
        case .openFolder(let id, _):
            openFolder(id: id)
        case .tapWord(let slug, let word):
            if let card = cards.first(where: { $0.slug == slug }) {
                if word.caseInsensitiveCompare(displayLabel(for: card)) == .orderedSame {
                    tap(card)
                } else {
                    tapForm(card, form: word)
                }
            }
        }
    }

    /// A small Food / juice tree so guided-search UI tests do not depend on a private board.
    func setChildCanSearch(_ on: Bool) {
        var next = settings
        next.childCanSearch = on ? true : nil
        settings = next
        cache.saveProfileSettings(settings, for: activeProfile)
    }

    func seedSearchTreeForTests() {
        let juice = Card(word: "juice", slug: "juice", imageURL: "", audioURL: "")
        let daddy = Card(word: "Daddy", slug: "daddy", imageURL: "", audioURL: "")
        let go = Card(word: "go", slug: "go", imageURL: "", audioURL: "")
        let food = BoardFolder(id: "food", name: "Food", parentId: nil, memberSlugs: ["juice"])
        seedLocalBoard(cards: [juice, daddy, go], folders: [food])
        hideAfterConfirm("daddy")
        setSearchQuery("")
        searchGuide = nil
    }
}
