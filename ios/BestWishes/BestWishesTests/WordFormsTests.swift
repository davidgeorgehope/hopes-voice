import XCTest
@testable import BestWishes

final class WordFormsTests: XCTestCase {
    func testThingsGetPlurals() {
        XCTAssertEqual(WordForms.forms(for: "car", as: .noun), ["car", "cars"])
        XCTAssertEqual(WordForms.forms(for: "box", as: .noun), ["box", "boxes"])
        XCTAssertEqual(WordForms.forms(for: "puppy", as: .noun), ["puppy", "puppies"])
        XCTAssertEqual(WordForms.forms(for: "toy", as: .noun), ["toy", "toys"])
        XCTAssertEqual(WordForms.forms(for: "child", as: .noun), ["child", "children"])
        XCTAssertEqual(WordForms.forms(for: "sheep", as: .noun), ["sheep"], "same form is not offered twice")
    }

    func testActionsGetTenses() {
        XCTAssertEqual(WordForms.forms(for: "go", as: .verb), ["go", "goes", "going", "went", "gone"])
        XCTAssertEqual(WordForms.forms(for: "eat", as: .verb), ["eat", "eats", "eating", "ate", "eaten"])
        XCTAssertEqual(WordForms.forms(for: "stop", as: .verb), ["stop", "stops", "stopping", "stopped"])
        XCTAssertEqual(WordForms.forms(for: "like", as: .verb), ["like", "likes", "liking", "liked"])
        XCTAssertEqual(WordForms.forms(for: "play", as: .verb), ["play", "plays", "playing", "played"])
        XCTAssertEqual(WordForms.forms(for: "cry", as: .verb), ["cry", "cries", "crying", "cried"])
        XCTAssertEqual(WordForms.forms(for: "help", as: .verb), ["help", "helps", "helping", "helped"])
        XCTAssertEqual(WordForms.forms(for: "want", as: .verb), ["want", "wants", "wanting", "wanted"])
    }

    func testDescribingWordsGetComparisons() {
        XCTAssertEqual(WordForms.forms(for: "big", as: .adjective), ["big", "bigger", "biggest"])
        XCTAssertEqual(WordForms.forms(for: "happy", as: .adjective), ["happy", "happier", "happiest"])
        XCTAssertEqual(WordForms.forms(for: "good", as: .adjective), ["good", "better", "best"])
        XCTAssertEqual(WordForms.forms(for: "nice", as: .adjective), ["nice", "nicer", "nicest"])
        XCTAssertEqual(WordForms.forms(for: "beautiful", as: .adjective), ["beautiful"])
    }

    func testPronounsOfferTheirFamily() {
        XCTAssertEqual(WordForms.forms(for: "I"), ["I", "me", "my", "mine", "myself"])
        XCTAssertEqual(WordForms.forms(for: "she"), ["she", "her", "hers", "herself"])
        XCTAssertEqual(WordForms.forms(for: "them").first, "them")
    }

    func testBaseKeepsItsSpellingAndPhrasesAreLeftAlone() {
        XCTAssertEqual(WordForms.forms(for: "Dog", as: .noun), ["Dog", "dogs"])
        XCTAssertEqual(WordForms.forms(for: "ice cream", as: .noun), ["ice cream"])
        XCTAssertEqual(WordForms.forms(for: "hello", as: .social), ["hello"])
    }

    @MainActor
    func testPickedFormGoesOnTheMessageBar() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-forms-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CardStore(api: APIClient(baseURL: APIClient.unreachableBaseURL), cache: AssetCache(root: root), player: SpeechPlayer())
        store.messageBar.speakOnTap = false
        let go = Card(word: "go", slug: "go", imageURL: "", audioURL: "")
        store.seedLocalBoard(cards: [go], folders: [])

        XCTAssertTrue(store.wordForms(for: go).contains("went"))
        store.tapForm(go, form: "went")
        store.tapForm(go, form: "go")

        XCTAssertEqual(store.strip.chips.map { store.chipLabel($0) }, ["went", "go"])
        XCTAssertEqual(store.strip.chips.map(\.text), ["went", nil])
        XCTAssertEqual(store.strip.slugs, ["go", "go"], "the chip keeps the button's picture")
    }

    @MainActor
    func testAWordOnTheBarChangesFormInPlace() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-forms-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CardStore(api: APIClient(baseURL: APIClient.unreachableBaseURL), cache: AssetCache(root: root), player: SpeechPlayer())
        store.messageBar.speakOnTap = false
        let i = Card(word: "I", slug: "i", imageURL: "", audioURL: "")
        let dog = Card(word: "dog", slug: "dog", imageURL: "", audioURL: "")
        store.seedLocalBoard(cards: [i, dog], folders: [])

        store.tap(i)
        store.tap(dog)
        store.tap(dog)
        let second = store.strip.chips[1]
        XCTAssertTrue(store.wordForms(forChip: second).contains("dogs"))
        store.changeChipForm(second.id, form: "dogs")
        XCTAssertEqual(store.strip.chips.map { store.chipLabel($0) }, ["I", "dogs", "dog"], "only that chip changes, in place")
        XCTAssertEqual(store.strip.chips[1].id, second.id)
        XCTAssertEqual(store.strip.slugs, ["i", "dog", "dog"], "it keeps the button's picture")

        store.changeChipForm(second.id, form: "dog")
        XCTAssertNil(store.strip.chips[1].text, "picking the word itself puts back the button's own word")

        store.addTypedToMessageBar("zebra")
        XCTAssertEqual(store.wordForms(forChip: store.strip.chips.last!), [], "typed words have no forms")
    }

    func testVerbLadderAddsOneTimeAtATime() {
        XCTAssertEqual(WordForms.visibleForms(for: "go", as: .verb, verbLevel: .now), ["go", "goes", "going"])
        XCTAssertEqual(WordForms.visibleForms(for: "go", as: .verb, verbLevel: .did), ["go", "goes", "going", "went"])
        XCTAssertEqual(WordForms.visibleForms(for: "go", as: .verb, verbLevel: .will), ["go", "goes", "going", "went", "will go"])
        XCTAssertEqual(WordForms.visibleForms(for: "go", as: .verb, verbLevel: .more), ["go", "goes", "going", "went", "will go", "gone"])
    }

    func testKindSwitchesHideAFamily() {
        let noNouns = WordForms.Kinds(nouns: false, verbs: true, pronouns: true, adjectives: true)
        XCTAssertEqual(WordForms.visibleForms(for: "car", as: .noun, kinds: noNouns), ["car"])
        let noVerbs = WordForms.Kinds(nouns: true, verbs: false, pronouns: true, adjectives: true)
        XCTAssertEqual(WordForms.visibleForms(for: "go", as: .verb, kinds: noVerbs), ["go"])
        let noPronouns = WordForms.Kinds(nouns: true, verbs: true, pronouns: false, adjectives: true)
        XCTAssertEqual(WordForms.visibleForms(for: "I", kinds: noPronouns), ["I"])
        let noAdj = WordForms.Kinds(nouns: true, verbs: true, pronouns: true, adjectives: false)
        XCTAssertEqual(WordForms.visibleForms(for: "big", as: .adjective, kinds: noAdj), ["big"])
    }

    func testVerbFormAgreesWithAPronounOnTheBar() {
        XCTAssertEqual(WordForms.agreeingPresent(verb: "go", pronoun: "I"), "go")
        XCTAssertEqual(WordForms.agreeingPresent(verb: "go", pronoun: "we"), "go")
        XCTAssertEqual(WordForms.agreeingPresent(verb: "go", pronoun: "he"), "goes")
        XCTAssertEqual(WordForms.agreeingPresent(verb: "go", pronoun: "she"), "goes")
        let now = WordForms.layout(for: "go", as: .verb, verbLevel: .now, agreeingPronoun: "he").first?.forms
        XCTAssertEqual(now, ["goes", "go", "going"])
    }

    @MainActor
    func testPreviewIsOffAndTheVerbLadderHonoursSettings() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-forms-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CardStore(api: APIClient(baseURL: APIClient.unreachableBaseURL), cache: AssetCache(root: root), player: SpeechPlayer())
        store.messageBar.speakOnTap = false
        XCTAssertFalse(store.settings.previewsWordForms)
        XCTAssertTrue(store.settings.wordFormKinds.nouns)
        XCTAssertTrue(store.settings.wordFormKinds.verbs)
        XCTAssertEqual(store.settings.resolvedVerbFormLevel, .more)

        let i = Card(word: "I", slug: "i", imageURL: "", audioURL: "")
        let he = Card(word: "he", slug: "he", imageURL: "", audioURL: "")
        let go = Card(word: "go", slug: "go", imageURL: "", audioURL: "")
        store.seedLocalBoard(cards: [i, he, go], folders: [])
        XCTAssertTrue(store.wordForms(for: go).contains("will go"))
        XCTAssertTrue(store.wordForms(for: go).contains("gone"))

        var next = store.settings
        next.verbFormLevel = .now
        store.settings = next
        XCTAssertEqual(store.wordForms(for: go), ["go", "goes", "going"])

        store.tap(i)
        XCTAssertEqual(store.lastPronounOnBar, "I")
        XCTAssertEqual(store.wordFormLayout(for: go).first?.forms.first, "go")
        store.clearStrip()
        store.tap(he)
        XCTAssertEqual(store.lastPronounOnBar, "he")
        XCTAssertEqual(store.wordFormLayout(for: go).first?.forms, ["goes", "go", "going"])
    }
}
