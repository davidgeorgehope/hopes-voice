import XCTest
@testable import BestWishes

/// Trace conformance: every action trace TLC generates from docs/models (docs/models/traces, made by
/// scripts/model-traces.py) is replayed against the real CardStore, and the real state must match the model
/// after every step. Android replays the same files in ModelTraceConformanceTest.kt.
@MainActor
final class ModelTraceConformanceTests: XCTestCase {
    private struct TraceFile<Trace: Decodable>: Decodable {
        let model: String
        let traces: [Trace]
    }

    private struct NavigationTrace: Decodable {
        let folders: [String]
        let homeButton: Bool
        let steps: [NavigationStep]
    }

    private struct NavigationStep: Decodable {
        let action: String
        let arg: String?
        let path: [String]
        let disk: [String]

        enum CodingKeys: String, CodingKey {
            case action = "do", arg, path, disk
        }
    }

    private struct SpeechTrace: Decodable {
        let speakOnTap: Bool
        let clearAfterSpeak: Bool
        let steps: [SpeechStep]
    }

    private struct SpeechStep: Decodable {
        let action: String
        let arg: String?
        let strip: [ModelChip]
        let said: [String]?

        enum CodingKeys: String, CodingKey {
            case action = "do", arg, strip, said
        }
    }

    /// One chip of the model's strip, written as [id, label].
    private struct ModelChip: Decodable {
        let id: Int
        let label: String

        init(from decoder: Decoder) throws {
            var pair = try decoder.unkeyedContainer()
            id = try pair.decode(Int.self)
            label = try pair.decode(String.self)
        }
    }

    private func load<Trace: Decodable>(_ model: String, as: Trace.Type) throws -> [Trace] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/models/traces/\(model).json")
        let file = try JSONDecoder().decode(TraceFile<Trace>.self, from: Data(contentsOf: url))
        XCTAssertEqual(file.model, model)
        return file.traces
    }

    private func card(_ word: String) -> Card {
        Card(word: word, slug: word, imageURL: "/v1/cards/\(word)/image", audioURL: "/v1/cards/\(word)/audio")
    }

    private func tempRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bw-traces-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    // MARK: navigation.tla

    /// navigation_trace.tla: folders a (on the root board) and b (inside a), when the server lists them.
    /// OpenFolder taps the folder cell on the open board; AfterWordOpen, GoHome and GoBack run a word's
    /// after-word jump (CardStore.applyAfterWord, which skips the buttons' guards); ButtonBack and ButtonHome are
    /// the folder bar buttons; Relaunch builds a new CardStore over the same files.
    func testNavigationTracesMatchTheModel() throws {
        let traces = try load("navigation", as: NavigationTrace.self)
        XCTAssertGreaterThan(traces.count, 100, "the TLC trace corpus is missing or truncated")
        var steps = 0
        for (number, trace) in traces.enumerated() {
            let root = try tempRoot()
            var store = CardStore(cache: AssetCache(root: root), player: SpeechPlayer())
            let folders = trace.folders.map { id in
                BoardFolder(id: id, name: "Folder \(id)", parentId: id == "b" ? "a" : nil, memberSlugs: ["word-\(id)"])
            }
            store.seedLocalBoard(cards: [card("hello"), card("word-a"), card("word-b")], folders: folders)
            store.setFollowUp(ButtonFollowUp(after: .home), for: "jump-home")
            store.setFollowUp(ButtonFollowUp(after: .back), for: "jump-back")
            for id in ["a", "b"] {
                store.setFollowUp(ButtonFollowUp(after: .folder(id)), for: "jump-\(id)")
            }
            XCTAssertEqual(store.folderPath, [], "trace \(number) starts at Home")

            for (index, step) in trace.steps.enumerated() {
                let at = "navigation trace \(number) step \(index) \(step.action)(\(step.arg ?? ""))"
                switch step.action {
                case "OpenFolder":
                    let id = try XCTUnwrap(step.arg, at)
                    let cell = store.currentItems.compactMap { item -> BoardFolder? in
                        if case .folder(let folder) = item, folder.id == id { return folder }
                        return nil
                    }.first
                    store.select(.folder(try XCTUnwrap(cell, "\(at): folder \(id) is not on the open board")))
                case "AfterWordOpen":
                    store.applyAfterWord(for: "jump-\(try XCTUnwrap(step.arg, at))")
                case "GoHome":
                    store.applyAfterWord(for: "jump-home")
                case "GoBack":
                    store.applyAfterWord(for: "jump-back")
                case "ButtonBack":
                    XCTAssertFalse(store.isAtRoot, "\(at): Back is enabled only inside a folder")
                    store.goBack()
                case "ButtonHome":
                    XCTAssertTrue(trace.homeButton, at)
                    XCTAssertFalse(store.isAtRoot, "\(at): Home is enabled only inside a folder")
                    store.goHome()
                case "Relaunch":
                    DeferredWrites.flush()
                    store = CardStore(cache: AssetCache(root: root), player: SpeechPlayer())
                default:
                    XCTFail("\(at): no replay for this model action")
                }
                XCTAssertEqual(store.folderPath, step.path, "\(at): CardStore.folderPath")
                XCTAssertEqual(store.isAtRoot, step.path.isEmpty, at)
                XCTAssertEqual(store.currentFolderName, step.path.last.map { "Folder \($0)" }, at)
                DeferredWrites.flush()
                XCTAssertEqual(AssetCache(root: root).loadFolderPath(for: store.activeProfile), step.disk, "\(at): saved folder path")
                steps += 1
            }
        }
        XCTAssertGreaterThan(steps, 500)
    }

    // MARK: speech.tla

    /// speech_trace.tla: tap a word, Back, Clear and Speak under each Speak on tap / Clear after speak setting.
    /// The strip must hold the model's chips (same identities, same order) after every step, and what the step
    /// starts saying (said) must be what SpeechPlayer was last asked to say.
    func testSpeechTracesMatchTheModel() throws {
        let traces = try load("speech", as: SpeechTrace.self)
        XCTAssertGreaterThan(traces.count, 100, "the TLC trace corpus is missing or truncated")
        var steps = 0
        for (number, trace) in traces.enumerated() {
            let player = SpeechPlayer()
            let store = CardStore(cache: AssetCache(root: try tempRoot()), player: player)
            store.seedLocalBoard(cards: [card("go"), card("stop")], folders: [])
            var bar = store.messageBar
            bar.speakOnTap = trace.speakOnTap
            bar.clearAfterSpeak = trace.clearAfterSpeak
            store.setMessageBar(bar)
            store.clearStrip()

            var chipIds: [Int: UUID] = [:]
            var lastSaid: [String] = []
            for (index, step) in trace.steps.enumerated() {
                let at = "speech trace \(number) step \(index) \(step.action)(\(step.arg ?? ""))"
                switch step.action {
                case "TapWord":
                    store.tap(card(try XCTUnwrap(step.arg, at)))
                    if let newest = step.strip.last, let chip = store.strip.chips.last {
                        chipIds[newest.id] = chipIds[newest.id] ?? chip.id
                    }
                case "Backspace":
                    store.backspaceStrip()
                case "Clear":
                    store.clearStrip()
                case "SpeakStrip":
                    store.speakStrip()
                default:
                    XCTFail("\(at): no replay for this model action")
                }
                XCTAssertEqual(store.strip.chips.map(\.card.word), step.strip.map(\.label), "\(at): strip words")
                XCTAssertEqual(store.strip.chips.map(\.id), step.strip.map { chipIds[$0.id] }, "\(at): strip chip identities")
                if let said = step.said { lastSaid = said }
                XCTAssertEqual(player.lastSpeakSequence, lastSaid, "\(at): what speech was last asked to say")
                steps += 1
            }
            player.stop()
        }
        XCTAssertGreaterThan(steps, 1000)
    }
}
