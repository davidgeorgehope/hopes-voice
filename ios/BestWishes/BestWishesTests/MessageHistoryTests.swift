import XCTest
@testable import BestWishes

@MainActor
final class MessageHistoryTests: XCTestCase {
    private var roots: [URL] = []

    override func tearDown() {
        roots.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    private func store() throws -> CardStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bw-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        roots.append(root)
        let cache = AssetCache(root: root)
        let cards = [
            Card(word: "I", slug: "i", imageURL: "", audioURL: ""),
            Card(word: "want", slug: "want", imageURL: "", audioURL: ""),
            Card(word: "more", slug: "more", imageURL: "", audioURL: ""),
        ]
        let store = CardStore(cache: cache, player: SpeechPlayer())
        store.seedLocalBoard(cards: cards, folders: [])
        return store
    }

    func testSpeakStripRecordsAMessageAndReplayPutsItBack() throws {
        let store = try store()
        store.strip.append(store.cards.first { $0.slug == "i" }!)
        store.strip.append(store.cards.first { $0.slug == "want" }!)
        store.strip.append(store.cards.first { $0.slug == "more" }!)
        store.recordSpokenMessage(from: store.strip.chips)
        XCTAssertEqual(store.messageHistory.count, 1)
        XCTAssertEqual(store.messageHistory[0].displayText, "I want more")

        store.clearStrip()
        store.replayHistory(store.messageHistory[0], speak: false)
        XCTAssertEqual(store.strip.chips.map { store.chipLabel($0) }, ["I", "want", "more"])
    }

    func testKeepingHistoryOffDoesNotRecord() throws {
        let store = try store()
        var settings = store.settings
        settings.keepMessageHistory = false
        store.updateSettings(settings)
        store.recordSpokenMessage(parts: [.init(slug: "i", text: "I")])
        XCTAssertTrue(store.messageHistory.isEmpty)
    }

    func testClearRemovesRowsButCapKeepsTheNewest() throws {
        let store = try store()
        for i in 0..<MessageHistory.cap + 5 {
            store.recordSpokenMessage(parts: [.init(slug: "typed:\(i)", text: "word \(i)")])
        }
        XCTAssertEqual(store.messageHistory.count, MessageHistory.cap)
        XCTAssertEqual(store.messageHistory.first?.displayText, "word \(MessageHistory.cap + 4)")
        store.clearMessageHistory()
        XCTAssertTrue(store.messageHistory.isEmpty)
    }

    func testGroupingTodayYesterdayAndEarlier() {
        let cal = Calendar(identifier: .gregorian)
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 15))!
        let today = MessageHistoryItem(spokenAt: now, parts: [.init(slug: "i", text: "I")])
        let yesterday = MessageHistoryItem(
            spokenAt: cal.date(byAdding: .day, value: -1, to: now)!,
            parts: [.init(slug: "want", text: "want")]
        )
        let earlier = MessageHistoryItem(
            spokenAt: cal.date(byAdding: .day, value: -5, to: now)!,
            parts: [.init(slug: "more", text: "more")]
        )
        let groups = MessageHistory.grouped([earlier, today, yesterday], now: now, calendar: cal)
        XCTAssertEqual(groups.map(\.group), [.today, .yesterday, .earlier])
        XCTAssertEqual(groups[0].items[0].displayText, "I")
        XCTAssertEqual(groups[1].items[0].displayText, "want")
        XCTAssertEqual(groups[2].items[0].displayText, "more")
    }

    func testHistorySurvivesAReloadAndSaveAsPhrase() throws {
        let store = try store()
        store.recordSpokenMessage(parts: [.init(slug: "i", text: "I"), .init(slug: "want", text: "want")])
        XCTAssertTrue(store.saveQuickPhrase(store.messageHistory[0].displayText))
        XCTAssertTrue(store.quickPhrases.phrases.contains("I want"))

        let again = CardStore(cache: store.cache, player: SpeechPlayer())
        XCTAssertEqual(again.messageHistory.first?.displayText, "I want")
    }
}
